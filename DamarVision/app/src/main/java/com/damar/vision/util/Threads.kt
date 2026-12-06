package com.damar.vision.util

import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

private val threadIds = AtomicInteger()

/** A single-thread executor whose thread has a readable name and the given Android priority. */
fun namedThreadExecutor(name: String, androidPriority: Int): ExecutorService =
    Executors.newSingleThreadExecutor { runnable ->
        Thread({
            android.os.Process.setThreadPriority(androidPriority)
            runnable.run()
        }, "$name-${threadIds.incrementAndGet()}").apply { isDaemon = true }
    }
