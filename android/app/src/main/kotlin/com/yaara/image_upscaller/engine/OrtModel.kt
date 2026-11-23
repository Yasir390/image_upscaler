package com.yaara.image_upscaller.engine

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.util.Log
import java.nio.FloatBuffer

/**
 * Thin wrapper around an ONNX Runtime session for image models with a single
 * NCHW float input and a single NCHW float output.
 */
class OrtModel(path: String, useAccelerator: Boolean) : AutoCloseable {

    private val env: OrtEnvironment = OrtEnvironment.getEnvironment()
    private val session: OrtSession
    private val inputName: String

    /** Fixed input height/width, or -1 when the model accepts any size. */
    val fixedHeight: Int
    val fixedWidth: Int

    init {
        session = createSession(path, useAccelerator)
        inputName = session.inputNames.first()
        val shape = (session.inputInfo.getValue(inputName).info as TensorInfo).shape
        fixedHeight = shape.getOrNull(2)?.toInt()?.takeIf { it > 0 } ?: -1
        fixedWidth = shape.getOrNull(3)?.toInt()?.takeIf { it > 0 } ?: -1
    }

    private fun createSession(path: String, useAccelerator: Boolean): OrtSession {
        fun options(accel: Boolean) = OrtSession.SessionOptions().apply {
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            // 4 threads: measured fastest once the phone heats up during long jobs
            // (8 threads only wins for the first few seconds), and keeps the phone cooler.
            val cores = Runtime.getRuntime().availableProcessors()
            setIntraOpNumThreads(cores.coerceIn(1, 4))
            if (accel) addNnapi()
        }
        fun open(opts: OrtSession.SessionOptions): OrtSession = env.createSession(path, opts)

        if (useAccelerator) {
            try {
                return open(options(true))
            } catch (e: Exception) {
                Log.w(TAG, "NNAPI session failed, falling back to CPU", e)
            }
        }
        return open(options(false))
    }

    /** Runs the model on [data] shaped [1, c, h, w]. Returns output data and its shape. */
    fun run(data: FloatArray, c: Int, h: Int, w: Int): Pair<FloatArray, LongArray> {
        OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1, c.toLong(), h.toLong(), w.toLong()))
            .use { input ->
                session.run(mapOf(inputName to input)).use { result ->
                    val out = result.get(0) as OnnxTensor
                    val fb = out.floatBuffer
                    val arr = FloatArray(fb.remaining())
                    fb.get(arr)
                    return arr to out.info.shape
                }
            }
    }

    override fun close() {
        session.close()
    }

    companion object {
        private const val TAG = "OrtModel"
    }
}

