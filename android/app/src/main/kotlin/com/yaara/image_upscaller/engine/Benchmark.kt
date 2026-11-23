package com.yaara.image_upscaller.engine

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.util.Log
import java.io.File
import java.nio.FloatBuffer

/**
 * Debug-only speed test of ONNX Runtime thread settings on the current device.
 * Trigger: adb shell am start -n com.yaara.image_upscaller/.MainActivity --es bench <downloaded model file names, comma separated>
 * Results go to logcat tag "Bench". Fixed-size models (GFPGAN) use their own input size.
 */
object Benchmark {
    private const val TAG = "Bench"

    fun run(modelsDir: File, files: List<String>, tile: Int = 224) {
        val env = OrtEnvironment.getEnvironment()
        val threadOptions = listOf(8, 6, 4)
        for (name in files) {
            val path = File(modelsDir, name).absolutePath
            if (!File(path).exists()) {
                Log.i(TAG, "$name missing"); continue
            }
            for (threads in threadOptions) {
                try {
                    val t0 = System.currentTimeMillis()
                    val opts = OrtSession.SessionOptions().apply {
                        setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                        setIntraOpNumThreads(threads)
                    }
                    env.createSession(path, opts).use { s ->
                        val load = System.currentTimeMillis() - t0
                        val shape = (s.inputInfo.values.first().info as TensorInfo).shape
                        val size = if (shape[3] > 0) shape[3].toInt() else tile
                        val input = FloatArray(3 * size * size) { (it % 255) / 255f }
                        val times = (0 until 2).map {
                            val t = System.currentTimeMillis()
                            OnnxTensor.createTensor(env, FloatBuffer.wrap(input), longArrayOf(1, 3, size.toLong(), size.toLong()))
                                .use { x -> s.run(mapOf(s.inputNames.first() to x)).use { } }
                            System.currentTimeMillis() - t
                        }
                        val best = times.min()
                        Log.i(TAG, "%-38s %dt  %dpx  load %5d ms  runs %s  => %.0f s per input MP".format(
                            name, threads, size, load, times, best * 1000.0 / (size * size)))
                    }
                } catch (e: Throwable) {
                    Log.i(TAG, "%-38s %dt FAILED: %s".format(name, threads, e.message?.take(160)))
                }
            }
        }
        Log.i(TAG, "benchmark finished")
    }
}
