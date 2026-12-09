package com.damar.vision.source

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import com.damar.vision.image.RoiConfig
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.DataInputStream
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean

class PcStreamSource(
    initialRoi: RoiConfig = RoiConfig(),
    private val port: Int = 5050,
) : FrameSource {

    override val type: SourceType = SourceType.PC_STREAM

    private val _state = MutableStateFlow<SourceState>(SourceState.Idle)
    override val state: StateFlow<SourceState> = _state.asStateFlow()

    @Volatile
    override var measuredFps: Float = 0f
        private set

    @Volatile
    private var roi: RoiConfig = initialRoi

    @Volatile
    private var preview: PreviewTarget.PlainSurface? = null

    private val running = AtomicBoolean(false)
    @Volatile
    private var serverSocket: ServerSocket? = null
    @Volatile
    private var clientSocket: Socket? = null
    private var workerThread: Thread? = null

    override fun start(consumer: FrameConsumer) {
        if (!running.compareAndSet(false, true)) return
        _state.value = SourceState.Starting
        workerThread = Thread({ runServer(consumer) }, "PcStreamSource").apply {
            isDaemon = true
            start()
        }
    }

    override fun stop() {
        running.set(false)
        runCatching { clientSocket?.close() }
        runCatching { serverSocket?.close() }
        workerThread?.interrupt()
        workerThread = null
        measuredFps = 0f
        _state.value = SourceState.Idle
    }

    override fun updateRoi(config: RoiConfig) {
        roi = config
    }

    override fun setPreviewTarget(target: PreviewTarget?): Boolean {
        if (target == null) {
            preview = null
            return true
        }
        val plain = target as? PreviewTarget.PlainSurface ?: return false
        preview = plain
        return true
    }

    override fun release() {
        stop()
    }

    private fun runServer(consumer: FrameConsumer) {
        val ip = findLocalIp()
        try {
            val server = ServerSocket(port)
            serverSocket = server
            while (running.get()) {
                _state.value = SourceState.Unavailable("Waiting for PC on $ip:$port")
                val socket = server.accept()
                clientSocket = socket
                socket.tcpNoDelay = true
                handleClient(socket, consumer, ip)
                runCatching { socket.close() }
                clientSocket = null
                measuredFps = 0f
            }
        } catch (e: Exception) {
            if (running.get()) {
                _state.value = SourceState.Error("PC stream error: ${e.message}", e)
            }
        } finally {
            runCatching { serverSocket?.close() }
            serverSocket = null
        }
    }

    private fun handleClient(socket: Socket, consumer: FrameConsumer, ip: String) {
        val input = DataInputStream(socket.getInputStream())
        val decodeOpts = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var buffer = ByteArray(64 * 1024)
        var lastW = -1
        var lastH = -1
        var framesInWindow = 0
        var windowStart = System.nanoTime()

        try {
            while (running.get()) {
                val len = input.readInt()
                if (len <= 0 || len > 4 * 1024 * 1024) break
                if (buffer.size < len) buffer = ByteArray(len)
                input.readFully(buffer, 0, len)

                val decoded = BitmapFactory.decodeByteArray(buffer, 0, len, decodeOpts) ?: continue
                val w = decoded.width
                val h = decoded.height

                if (w != lastW || h != lastH) {
                    lastW = w
                    lastH = h
                    _state.value = SourceState.Streaming(
                        StreamInfo(w, h, 60, "PC Stream ($ip:$port)")
                    )
                }

                drawPreview(decoded)

                val outSize = roi.outputSize
                val frameBitmap = if (w == outSize && h == outSize) {
                    decoded
                } else {
                    val scaled = Bitmap.createScaledBitmap(decoded, outSize, outSize, true)
                    decoded.recycle()
                    scaled
                }

                val now = System.nanoTime()
                framesInWindow++
                val elapsed = now - windowStart
                if (elapsed >= 1_000_000_000L) {
                    measuredFps = framesInWindow * 1_000_000_000f / elapsed
                    framesInWindow = 0
                    windowStart = now
                }

                val frame = Frame(
                    pooled = null,
                    timestampNanos = now,
                    sourceWidth = w,
                    sourceHeight = h,
                    roiInSource = Rect(0, 0, w, h),
                    sourceType = SourceType.PC_STREAM,
                    ownedBitmap = frameBitmap,
                )
                consumer.onFrame(frame)
            }
        } catch (_: Exception) {
            // Client disconnected; loop will wait for reconnection.
        }
    }

    private fun drawPreview(bitmap: Bitmap) {
        val target = preview ?: return
        if (!target.surface.isValid) return
        var canvas: Canvas? = null
        try {
            canvas = target.surface.lockCanvas(null)
            canvas.drawColor(Color.BLACK)
            val dst = Rect(0, 0, canvas.width, canvas.height)
            canvas.drawBitmap(bitmap, null, dst, null)
        } catch (_: Exception) {
        } finally {
            if (canvas != null) {
                runCatching { target.surface.unlockCanvasAndPost(canvas) }
            }
        }
    }

    private fun findLocalIp(): String {
        return try {
            NetworkInterface.getNetworkInterfaces()?.toList()
                ?.flatMap { it.inetAddresses.toList() }
                ?.firstOrNull { !it.isLoopbackAddress && it is Inet4Address }
                ?.hostAddress ?: "127.0.0.1"
        } catch (_: Exception) {
            "127.0.0.1"
        }
    }
}
