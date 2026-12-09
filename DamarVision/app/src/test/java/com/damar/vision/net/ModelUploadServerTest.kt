package com.damar.vision.net

import com.damar.vision.detector.ModelFileStore
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.Proxy
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class ModelUploadServerTest {

    @get:Rule
    val tmp = TemporaryFolder()

    private lateinit var store: ModelFileStore
    private lateinit var server: ModelUploadServer
    private lateinit var running: ModelUploadServer.State.Running
    private val uploaded = CopyOnWriteArrayList<File>()
    private var uploadLatch = CountDownLatch(1)

    @Before
    fun setUp() {
        store = ModelFileStore(tmp.newFolder("models"), maxBytes = 1_000_000)
        server = ModelUploadServer(
            store,
            onUploaded = { uploaded += it; uploadLatch.countDown() },
            ports = 18080..18120,
            bindAddress = InetAddress.getLoopbackAddress(),
        )
        running = server.start() as ModelUploadServer.State.Running
    }

    @After
    fun tearDown() = server.stop()

    private class Reply(val status: Int, val body: String)

    private fun call(method: String, path: String, body: ByteArray? = null): Reply {
        val url = URL("http://127.0.0.1:${running.port}$path")
        val c = url.openConnection(Proxy.NO_PROXY) as HttpURLConnection
        c.requestMethod = method
        c.connectTimeout = 5000
        c.readTimeout = 5000
        if (body != null) {
            c.doOutput = true
            c.setFixedLengthStreamingMode(body.size)
            c.outputStream.use { it.write(body) }
        }
        val status = c.responseCode
        val text = (if (status < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() }.orEmpty()
        c.disconnect()
        return Reply(status, text)
    }

    private fun q(name: String) = URLEncoder.encode(name, "UTF-8").replace("+", "%20")
    private val t get() = running.token

    @Test
    fun requestsWithoutTheTokenAreRefused() {
        assertEquals(403, call("GET", "/").status)
        assertEquals(403, call("GET", "/?t=wrong").status)
        assertEquals(403, call("POST", "/api/upload?name=x.tflite", ByteArray(10)).status)
        assertTrue(store.list().isEmpty())
    }

    @Test
    fun servesTheUploadPage() {
        val r = call("GET", "/?t=$t")
        assertEquals(200, r.status)
        assertTrue(r.body.contains("Drop .tflite files here"))
        // Kept for visual review alongside the UI snapshots.
        File("build/snapshots").apply { mkdirs() }.resolve("upload_page.html").writeText(r.body)
    }

    @Test
    fun uploadStoresFileListsItAndNotifies() {
        val data = ByteArray(200_000) { (it % 251).toByte() }
        val r = call("POST", "/api/upload?t=$t&name=${q("my model.tflite")}", data)
        assertEquals(r.body, 200, r.status)
        assertTrue(r.body.contains("\"ok\":true"))
        assertTrue(uploadLatch.await(5, TimeUnit.SECONDS))

        val saved = File(store.dir, "my model.tflite")
        assertTrue(saved.readBytes().contentEquals(data))
        assertEquals(saved.absolutePath, uploaded.single().absolutePath)

        val list = call("GET", "/api/models?t=$t")
        assertEquals(200, list.status)
        assertEquals("""[{"name":"my model.tflite","size":200000}]""", list.body)
    }

    @Test
    fun badNamesAndOversizeUploadsAreRejected() {
        val traversal = call("POST", "/api/upload?t=$t&name=${q("../escape.tflite")}", ByteArray(10))
        assertEquals(400, traversal.status)
        val wrongType = call("POST", "/api/upload?t=$t&name=run.sh", ByteArray(10))
        assertEquals(400, wrongType.status)
        val tooBig = call("POST", "/api/upload?t=$t&name=big.tflite", ByteArray(1_000_001))
        assertEquals(400, tooBig.status)
        assertTrue(store.list().isEmpty())
        assertTrue(File(store.dir.parentFile, "escape.tflite").exists().not())
    }

    @Test
    fun unknownPathIs404AndRestartGivesNewToken() {
        assertEquals(404, call("GET", "/nope?t=$t").status)
        val first = t
        server.stop()
        running = server.start() as ModelUploadServer.State.Running
        assertTrue(first != running.token)
        assertEquals(403, call("GET", "/?t=$first").status)
    }

    @Test
    fun tokensUseTheUnambiguousAlphabet() {
        repeat(50) {
            val token = ModelUploadServer.newToken()
            assertEquals(8, token.length)
            assertTrue(token.none { it in "01ilo" })
        }
    }
}
