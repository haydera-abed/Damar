package com.damar.hidcontroller.transport

import com.damar.hidcontroller.ConnectionState
import com.damar.hidcontroller.TransportMode
import kotlinx.coroutines.flow.StateFlow

/** One mouse report: full button state plus relative motion. */
public data class MouseReport(
    /** [com.damar.hidcontroller.MouseButton] masks OR-ed together. */
    val buttons: Int,
    /** -127..127 */
    val dx: Int,
    /** -127..127, positive = down */
    val dy: Int,
    /** -127..127, positive = scroll up. Ignored by transports without [MouseTransport.supportsWheel]. */
    val wheel: Int = 0,
)

/**
 * A link that delivers [MouseReport]s to a host.
 *
 * [HidMouseController][com.damar.hidcontroller.HidMouseController] never calls [send] concurrently
 * with itself, so implementations do not need to serialise writes.
 */
public interface MouseTransport {
    public val mode: TransportMode
    public val state: StateFlow<ConnectionState>
    public val supportsWheel: Boolean

    /**
     * Sets up the link. Returns once the transport is [ConnectionState.Connected], is waiting for its
     * peer ([ConnectionState.Connecting]) or has failed ([ConnectionState.Error]); it does not throw
     * except for cancellation. Calling it while already connected or connecting does nothing.
     */
    public suspend fun connect()

    /** Sends one report. Returns false if it could not be delivered. */
    public suspend fun send(report: MouseReport): Boolean

    /** Tears the link down and returns to [ConnectionState.Idle]. Safe to call in any state. */
    public suspend fun disconnect()
}

/** Creates the transport for a mode; lets apps and tests substitute their own. */
public fun interface TransportFactory {
    public fun create(mode: TransportMode, config: com.damar.hidcontroller.ControllerConfig): MouseTransport
}
