package com.damar.hidcontroller

import com.damar.hidcontroller.motion.MotionConfig
import com.damar.hidcontroller.motion.MotionProcessor
import com.damar.hidcontroller.transport.MouseReport
import com.damar.hidcontroller.transport.MouseTransport
import com.damar.hidcontroller.transport.TransportFactory
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.Closeable
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Sends pointer motion and clicks to a PC over a switchable [TransportMode].
 *
 * Create it with the `HidMouseController(context, config)` factory function. All input methods
 * ([move], [click], [press], ...) are non-blocking and safe to call from any thread, including an
 * `AccessibilityService` or a sensor callback. Motion is accumulated and flushed at
 * [ControllerConfig.reportRateHz]; button changes are sent immediately after any motion that came
 * before them, so a click lands where the pointer visibly is.
 *
 * Call [close] when done (e.g. in `onDestroy`), which releases held buttons and tears down the link.
 */
@OptIn(ExperimentalCoroutinesApi::class)
public class HidMouseController(
    initialConfig: ControllerConfig = ControllerConfig(),
    private val transportFactory: TransportFactory,
    /** Must not run two tasks in parallel; the report loop relies on it. Tests pass a test dispatcher. */
    private val dispatcher: CoroutineDispatcher = Dispatchers.Default.limitedParallelism(1),
    /** Monotonic clock in nanoseconds. */
    private val nanoTime: () -> Long = System::nanoTime,
) : Closeable {

    private sealed interface Command {
        data class Press(val mask: Int) : Command
        data class Release(val mask: Int) : Command
        data class SetButtons(val mask: Int) : Command
        data class Scroll(val steps: Int) : Command
    }

    private val scope = CoroutineScope(SupervisorJob() + dispatcher + CoroutineName("HidMouseController"))
    private val closed = AtomicBoolean(false)
    private val lifecycleMutex = Mutex()
    private val sendMutex = Mutex()
    private val processor = MotionProcessor(initialConfig.motion)
    private val commands = Channel<Command>(Channel.UNLIMITED)
    private val wakeSignal = Channel<Unit>(Channel.CONFLATED)
    private val activeTransport = MutableStateFlow<MouseTransport?>(null)
    private var connectJob: Job? = null // guarded by lifecycleMutex

    // Confined to [dispatcher].
    private var buttons = 0
    private var lastSendAtNs = 0L

    /** Current configuration. Assigning applies motion and timing changes immediately. */
    @Volatile
    public var config: ControllerConfig = initialConfig
        set(value) {
            field = value
            processor.config = value.motion
            wake()
        }

    /** Shortcut for the motion part of [config]. */
    public var motionConfig: MotionConfig
        get() = config.motion
        set(value) {
            config = config.copy(motion = value)
        }

    /** The selected transport mode, or null when disconnected. */
    public val mode: StateFlow<TransportMode?> =
        activeTransport.map { it?.mode }.stateIn(scope, SharingStarted.Eagerly, null)

    /** State of the active transport, [ConnectionState.Idle] when there is none. */
    public val connectionState: StateFlow<ConnectionState> =
        activeTransport
            .flatMapLatest { it?.state ?: flowOf(ConnectionState.Idle) }
            .stateIn(scope, SharingStarted.Eagerly, ConnectionState.Idle)

    init {
        scope.launch { runReportLoop() }
        scope.launch { connectionState.collect { wake() } }
    }

    // ---------------------------------------------------------------------------------------------
    // Connection
    // ---------------------------------------------------------------------------------------------

    /**
     * Connects with [mode], first tearing down a transport of the other mode (switching modes).
     * Does nothing if [mode] is already connected or connecting. Watch [connectionState] for progress;
     * a Bluetooth link stays in [ConnectionState.Connecting] until a host connects.
     */
    public suspend fun connect(mode: TransportMode) {
        check(!closed.get()) { "controller is closed" }
        val job = lifecycleMutex.withLock {
            val current = activeTransport.value
            val running = connectJob
            if (current != null && current.mode == mode) {
                if (running != null && running.isActive) return running.join()
                val state = current.state.value
                if (state is ConnectionState.Connected || state is ConnectionState.Connecting) return
            }
            stopCurrent()
            val transport = transportFactory.create(mode, config)
            activeTransport.value = transport
            // Run on the controller's scope so that disconnect() can cancel a connect that is waiting
            // on the user (USB permission dialog) or the system.
            scope.launch { transport.connect() }.also { connectJob = it }
        }
        job.join()
    }

    /** Fire-and-forget [connect] on the controller's own scope. */
    public fun connectAsync(mode: TransportMode): Job = scope.launch { connect(mode) }

    /** Releases held buttons, then disconnects the active transport. Cancels a connect in progress. */
    public suspend fun disconnect() {
        lifecycleMutex.withLock { stopCurrent() }
    }

    // Caller holds [lifecycleMutex].
    private suspend fun stopCurrent() {
        connectJob?.cancelAndJoin()
        connectJob = null
        val current = activeTransport.value ?: return
        activeTransport.value = null
        teardown(current)
    }

    private suspend fun teardown(transport: MouseTransport) {
        withContext(dispatcher) {
            if (buttons != 0 && transport.state.value is ConnectionState.Connected) {
                send(transport, MouseReport(buttons = 0, dx = 0, dy = 0))
            }
            buttons = 0
            processor.reset()
        }
        try {
            transport.disconnect()
        } catch (e: Exception) {
            // Nothing useful to do: the transport is being discarded.
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Input
    // ---------------------------------------------------------------------------------------------

    /** Adds raw relative motion; it goes through the [MotionConfig] pipeline. */
    public fun move(dx: Float, dy: Float) {
        if (closed.get()) return
        processor.submit(dx, dy)
        wake()
    }

    public fun press(button: MouseButton = MouseButton.LEFT): Unit = enqueue(Command.Press(button.mask))

    public fun release(button: MouseButton = MouseButton.LEFT): Unit = enqueue(Command.Release(button.mask))

    public fun releaseAll(): Unit = enqueue(Command.SetButtons(0))

    /** Scrolls by wheel notches, positive = up. Bluetooth only; the serial protocol has no wheel. */
    public fun scroll(steps: Int) {
        if (steps != 0) enqueue(Command.Scroll(steps))
    }

    /** Press, hold for [ControllerConfig.clickDurationMs], release. Motion keeps flowing meanwhile. */
    public fun click(button: MouseButton = MouseButton.LEFT): Job = clicks(button, count = 1)

    public fun doubleClick(button: MouseButton = MouseButton.LEFT): Job = clicks(button, count = 2)

    private fun clicks(button: MouseButton, count: Int): Job {
        if (closed.get()) return Job().apply { cancel() }
        return scope.launch {
            repeat(count) { i ->
                if (i > 0) delay(config.doubleClickGapMs)
                enqueue(Command.Press(button.mask))
                delay(config.clickDurationMs)
                enqueue(Command.Release(button.mask))
            }
        }
    }

    private fun enqueue(command: Command) {
        if (closed.get()) return
        commands.trySend(command)
        wake()
    }

    private fun wake() {
        wakeSignal.trySend(Unit)
    }

    // ---------------------------------------------------------------------------------------------
    // Report loop
    // ---------------------------------------------------------------------------------------------

    private suspend fun runReportLoop() {
        var nextTickNs = nanoTime()
        while (currentCoroutineContext().isActive) {
            val transport = activeTransport.value
            if (transport == null || transport.state.value !is ConnectionState.Connected) {
                // Nothing can be delivered: drop input instead of replaying stale motion on reconnect.
                buttons = 0
                processor.reset()
                while (commands.tryReceive().isSuccess) Unit
                wakeSignal.receive()
                nextTickNs = nanoTime()
                continue
            }
            val cfg = config

            // Motion first: everything submitted before a button command reaches the host before it.
            val delta = processor.tick()
            if (!delta.isZero) send(transport, MouseReport(buttons, delta.dx, delta.dy))

            while (true) {
                val command = commands.tryReceive().getOrNull() ?: break
                apply(transport, command)
            }

            if (buttons != 0 && nanoTime() - lastSendAtNs >= cfg.heartbeatIntervalMs * NANOS_PER_MILLI) {
                send(transport, MouseReport(buttons, 0, 0))
            }

            if (processor.isIdle && commands.isEmpty) {
                // Sleep until new input arrives (or the next heartbeat is due) instead of ticking.
                if (buttons != 0) {
                    withTimeoutOrNull(cfg.heartbeatIntervalMs) { wakeSignal.receive() }
                } else {
                    wakeSignal.receive()
                }
                nextTickNs = nanoTime()
            } else {
                val periodNs = NANOS_PER_SECOND / cfg.reportRateHz
                nextTickNs += periodNs
                val now = nanoTime()
                if (nextTickNs - now < -periodNs) nextTickNs = now // fell behind; don't burst to catch up
                val sleepNs = nextTickNs - now
                if (sleepNs > 0) delay((sleepNs + NANOS_PER_MILLI - 1) / NANOS_PER_MILLI)
            }
        }
    }

    private suspend fun apply(transport: MouseTransport, command: Command) {
        when (command) {
            is Command.Press -> setButtons(transport, buttons or command.mask)
            is Command.Release -> setButtons(transport, buttons and command.mask.inv())
            is Command.SetButtons -> setButtons(transport, command.mask)
            is Command.Scroll -> if (transport.supportsWheel) {
                var remaining = command.steps
                while (remaining != 0) {
                    val step = remaining.coerceIn(-MotionProcessor.MAX_REPORT_DELTA, MotionProcessor.MAX_REPORT_DELTA)
                    send(transport, MouseReport(buttons, 0, 0, wheel = step))
                    remaining -= step
                }
            }
        }
    }

    private suspend fun setButtons(transport: MouseTransport, newButtons: Int) {
        if (newButtons == buttons) return
        buttons = newButtons
        send(transport, MouseReport(buttons, 0, 0))
    }

    private suspend fun send(transport: MouseTransport, report: MouseReport) {
        sendMutex.withLock {
            val ok = try {
                transport.send(report)
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                false
            }
            if (ok) lastSendAtNs = nanoTime()
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Shutdown
    // ---------------------------------------------------------------------------------------------

    /** Releases buttons, disconnects and stops the controller. Returns immediately; idempotent. */
    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        commands.close()
        // NonCancellable as the parent so that cancelling [scope] below does not abort the teardown.
        CoroutineScope(dispatcher + NonCancellable).launch {
            try {
                disconnect()
            } finally {
                scope.cancel()
            }
        }
    }

    private companion object {
        const val NANOS_PER_MILLI = 1_000_000L
        const val NANOS_PER_SECOND = 1_000_000_000L
    }
}
