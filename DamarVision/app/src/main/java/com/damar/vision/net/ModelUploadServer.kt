package com.damar.vision.net

import com.damar.vision.detector.ModelFileStore
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.BufferedInputStream
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.net.BindException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.net.URLDecoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * A minimal HTTP/1.1 server for pushing models from a PC on the same network.
 *
 * - `GET /` serves a drag-and-drop page; `GET /api/models` lists stored files; `POST /api/upload?name=`
 *   stores the raw request body through [ModelFileStore] (name checks, size limit, atomic rename).
 * - Every request must carry the random access token (`?t=...`) shown in the app, so other devices on
 *   the network cannot upload just by finding the port. The token changes each time the server starts.
 * - One connection per request (`Connection: close`), two handler threads, 30 s socket timeouts.
 *
 * Plain `java.net` with no Android dependencies, so it runs in JVM unit tests.
 */
class ModelUploadServer(
    private val store: ModelFileStore,
    /** Called on a server thread after each file is stored. */
    private val onUploaded: (File) -> Unit,
    private val ports: IntRange = DEFAULT_PORTS,
    /** Address to listen on; null means every interface (needed for Wi-Fi access). */
    private val bindAddress: InetAddress? = null,
) {
    sealed interface State {
        data object Stopped : State
        data class Running(val port: Int, val token: String) : State
        data class Failed(val message: String) : State
    }

    private val _state = MutableStateFlow<State>(State.Stopped)
    val state: StateFlow<State> = _state.asStateFlow()

    private val lock = Any()
    private var serverSocket: ServerSocket? = null
    private var acceptThread: Thread? = null
    private var handlers: ExecutorService? = null

    /** Starts listening on the first free port in [ports]. Returns the running state, or Failed. */
    fun start(): State = synchronized(lock) {
        (_state.value as? State.Running)?.let { return it }
        val token = newToken()
        var socket: ServerSocket? = null
        for (port in ports) {
            try {
                socket = ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(bindAddress, port), BACKLOG)
                }
                break
            } catch (e: BindException) {
                continue
            } catch (e: IOException) {
                _state.value = State.Failed("Cannot open a server socket: ${e.message}")
                return _state.value
            }
        }
        if (socket == null) {
            _state.value = State.Failed("Ports ${ports.first}-${ports.last} are all in use")
            return _state.value
        }

        val pool = Executors.newFixedThreadPool(HANDLER_THREADS) { r ->
            Thread(r, "upload-http").apply { isDaemon = true }
        }
        val running = State.Running(socket.localPort, token)
        serverSocket = socket
        handlers = pool
        acceptThread = Thread({ acceptLoop(socket, pool, token) }, "upload-accept").apply {
            isDaemon = true
            start()
        }
        _state.value = running
        running
    }

    fun stop() = synchronized(lock) {
        serverSocket?.close() // unblocks accept()
        serverSocket = null
        handlers?.shutdownNow()
        handlers = null
        acceptThread = null
        _state.value = State.Stopped
    }

    private fun acceptLoop(socket: ServerSocket, pool: ExecutorService, token: String) {
        while (!socket.isClosed) {
            val client = try {
                socket.accept()
            } catch (e: SocketException) {
                break // closed by stop()
            } catch (e: IOException) {
                continue
            }
            try {
                pool.execute { client.use { handle(it, token) } }
            } catch (e: RejectedExecutionException) {
                client.close()
            }
        }
    }

    private class Request(val method: String, val path: String, val query: Map<String, String>, val headers: Map<String, String>)

    private fun handle(client: Socket, token: String) {
        client.soTimeout = SOCKET_TIMEOUT_MS
        val input = BufferedInputStream(client.getInputStream())
        val out = client.getOutputStream()
        val request = try {
            readRequest(input)
        } catch (e: IOException) {
            return respond(out, 400, "text/plain", "Bad request")
        } ?: return

        if (!tokenMatches(request.query["t"], token)) {
            return respond(out, 403, "text/plain; charset=utf-8",
                "Missing or wrong access token. Open the full address shown in the app.")
        }

        when {
            request.method == "GET" && request.path == "/" ->
                respond(out, 200, "text/html; charset=utf-8", UploadPage.HTML)
            request.method == "GET" && request.path == "/api/models" ->
                respond(out, 200, "application/json", listJson())
            request.method == "POST" && request.path == "/api/upload" -> upload(request, input, out)
            else -> respond(out, 404, "text/plain", "Not found")
        }
    }

    private fun upload(request: Request, input: BufferedInputStream, out: OutputStream) {
        val name = request.query["name"]
            ?: return respond(out, 400, "application/json", errorJson("Missing ?name="))
        val length = request.headers["content-length"]?.toLongOrNull()
            ?: return respond(out, 411, "application/json", errorJson("Content-Length is required"))
        val saved = try {
            store.save(name, input, expectedLength = length)
        } catch (e: IOException) {
            return respond(out, 400, "application/json", errorJson(e.message ?: "Upload failed"))
        }
        try {
            onUploaded(saved)
        } finally {
            respond(out, 200, "application/json", """{"ok":true,"name":${jsonString(saved.name)},"size":${saved.length()}}""")
        }
    }

    /** Reads the request line and headers (up to [MAX_HEADER_BYTES]); null when the client hung up. */
    private fun readRequest(input: BufferedInputStream): Request? {
        val lines = mutableListOf<String>()
        val line = StringBuilder()
        var total = 0
        while (true) {
            val b = input.read()
            if (b < 0) return null
            if (++total > MAX_HEADER_BYTES) throw IOException("Headers too large")
            when (b) {
                '\r'.code -> Unit
                '\n'.code -> {
                    if (line.isEmpty()) break
                    lines += line.toString()
                    line.setLength(0)
                }
                else -> line.append(b.toChar())
            }
        }
        val parts = lines.firstOrNull()?.split(' ') ?: throw IOException("Empty request")
        if (parts.size < 3) throw IOException("Malformed request line")
        val target = parts[1]
        val path = target.substringBefore('?')
        val query = target.substringAfter('?', "").split('&').filter { it.isNotEmpty() }.associate { pair ->
            val k = pair.substringBefore('=')
            val v = pair.substringAfter('=', "")
            decode(k) to decode(v)
        }
        val headers = lines.drop(1).associate { h ->
            h.substringBefore(':').trim().lowercase() to h.substringAfter(':', "").trim()
        }
        return Request(parts[0].uppercase(), path, query, headers)
    }

    private fun decode(s: String): String = try {
        URLDecoder.decode(s, "UTF-8")
    } catch (e: IllegalArgumentException) {
        s
    }

    private fun listJson(): String = store.list().joinToString(",", "[", "]") { f ->
        """{"name":${jsonString(f.name)},"size":${f.length()}}"""
    }

    private fun errorJson(message: String) = """{"ok":false,"error":${jsonString(message)}}"""

    private fun respond(out: OutputStream, status: Int, type: String, body: String) {
        val bytes = body.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $status ${reason(status)}\r\n" +
            "Content-Type: $type\r\n" +
            "Content-Length: ${bytes.size}\r\n" +
            "Cache-Control: no-store\r\n" +
            "X-Content-Type-Options: nosniff\r\n" +
            "Connection: close\r\n\r\n"
        try {
            out.write(head.toByteArray(Charsets.US_ASCII))
            out.write(bytes)
            out.flush()
        } catch (e: IOException) {
            // Client went away; nothing to do.
        }
    }

    private fun reason(status: Int) = when (status) {
        200 -> "OK"
        400 -> "Bad Request"
        403 -> "Forbidden"
        404 -> "Not Found"
        411 -> "Length Required"
        else -> "Error"
    }

    companion object {
        val DEFAULT_PORTS = 8080..8090
        private const val BACKLOG = 8
        private const val HANDLER_THREADS = 2
        private const val SOCKET_TIMEOUT_MS = 30_000
        private const val MAX_HEADER_BYTES = 16 * 1024
        private const val TOKEN_CHARS = "abcdefghjkmnpqrstuvwxyz23456789"

        /** Eight characters from an unambiguous alphabet: about 39 bits, ample for a session on a LAN. */
        fun newToken(random: SecureRandom = SecureRandom()): String =
            String(CharArray(8) { TOKEN_CHARS[random.nextInt(TOKEN_CHARS.length)] })

        private fun tokenMatches(given: String?, expected: String): Boolean =
            given != null && MessageDigest.isEqual(given.toByteArray(), expected.toByteArray())

        fun jsonString(s: String): String = buildString {
            append('"')
            for (c in s) when {
                c == '"' -> append("\\\"")
                c == '\\' -> append("\\\\")
                c < ' ' -> append("\\u%04x".format(c.code))
                else -> append(c)
            }
            append('"')
        }
    }
}
