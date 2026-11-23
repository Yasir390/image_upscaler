package com.yaara.image_upscaller.engine

import java.util.concurrent.atomic.AtomicBoolean

class CancelledException : RuntimeException("Cancelled by user")

class CancelToken {
    private val flag = AtomicBoolean(false)
    fun cancel() = flag.set(true)
    val isCancelled: Boolean get() = flag.get()
    fun throwIfCancelled() {
        if (flag.get()) throw CancelledException()
    }
}
