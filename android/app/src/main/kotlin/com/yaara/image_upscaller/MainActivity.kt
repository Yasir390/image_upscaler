package com.yaara.image_upscaller

import android.app.ActivityManager
import android.content.Context
import android.graphics.BitmapFactory
import androidx.exifinterface.media.ExifInterface
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import com.yaara.image_upscaller.engine.Benchmark
import com.yaara.image_upscaller.engine.CancelToken
import com.yaara.image_upscaller.engine.CancelledException
import com.yaara.image_upscaller.engine.EnhancePipeline
import com.yaara.image_upscaller.engine.EnhanceRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var progressSink: EventChannel.EventSink? = null
    @Volatile private var currentJob: CancelToken? = null
    private var lastProgressAt = 0L

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // Debug-only: adb shell am start -n <pkg>/.MainActivity --es bench file1.onnx,file2.onnx
        val bench = intent?.getStringExtra("bench")
        val debuggable = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (bench != null && debuggable) {
            worker.execute { Benchmark.run(java.io.File(filesDir, "models"), bench.split(',')) }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, "$CHANNEL/progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                progressSink = events
            }

            override fun onCancel(arguments: Any?) {
                progressSink = null
            }
        })

        MethodChannel(messenger, "$CHANNEL/engine").setMethodCallHandler { call, result ->
            when (call.method) {
                "enhance" -> enhance(call.arguments as Map<*, *>, result)
                "cancel" -> {
                    currentJob?.cancel()
                    result.success(null)
                }
                "deviceInfo" -> result.success(deviceInfo())
                "imageInfo" -> result.success(imageInfo(call.argument<String>("path")!!))
                else -> result.notImplemented()
            }
        }
    }

    private fun enhance(args: Map<*, *>, result: MethodChannel.Result) {
        if (currentJob != null) {
            result.error("busy", "Another image is still being processed", null)
            return
        }
        val request = try {
            EnhanceRequest.fromMap(args)
        } catch (e: Exception) {
            result.error("bad_args", e.message, null)
            return
        }
        val token = CancelToken()
        currentJob = token
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        worker.execute {
            try {
                val res = EnhancePipeline(request, token) { stage, progress, detail ->
                    val now = System.currentTimeMillis()
                    if (now - lastProgressAt < 80 && progress < 1.0) return@EnhancePipeline
                    lastProgressAt = now
                    main.post {
                        progressSink?.success(mapOf("stage" to stage, "progress" to progress, "detail" to detail))
                    }
                }.run()
                finish {
                    result.success(
                        mapOf(
                            "path" to res.path,
                            "width" to res.width,
                            "height" to res.height,
                            "faces" to res.faces,
                            "inputWidth" to res.inputWidth,
                            "inputHeight" to res.inputHeight,
                            "passes" to res.passes.map {
                                mapOf("model" to it.modelPath, "pixels" to it.inputPixels, "ms" to it.millis)
                            },
                            "faceMs" to res.faceMillis,
                        )
                    )
                }
            } catch (e: CancelledException) {
                finish { result.error("cancelled", "Cancelled", null) }
            } catch (e: OutOfMemoryError) {
                finish { result.error("oom", "Not enough memory. Try a lower scale or a smaller output size in Settings.", null) }
            } catch (e: Throwable) {
                android.util.Log.e("EnhancePipeline", "enhance failed", e)
                finish { result.error("failed", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun finish(block: () -> Unit) {
        main.post {
            currentJob = null
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            block()
        }
    }

    /** Displayed size of an image (EXIF rotation applied) without decoding pixels. */
    private fun imageInfo(path: String): Map<String, Any> {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, o)
        val rotated = try {
            ExifInterface(path).rotationDegrees % 180 != 0
        } catch (_: Exception) {
            false
        }
        val w = if (rotated) o.outHeight else o.outWidth
        val h = if (rotated) o.outWidth else o.outHeight
        return mapOf("width" to w, "height" to h)
    }

    private fun deviceInfo(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        return mapOf(
            "totalRamMb" to (mem.totalMem / (1024 * 1024)),
            "heapMb" to (Runtime.getRuntime().maxMemory() / (1024 * 1024)),
            "cores" to Runtime.getRuntime().availableProcessors(),
            "fp16" to cpuSupportsFp16(),
        )
    }

    /** ARMv8.2 half-precision arithmetic ("asimdhp"): fp16 models then run ~1.5x faster. */
    private fun cpuSupportsFp16(): Boolean = try {
        java.io.File("/proc/cpuinfo").readLines()
            .filter { it.startsWith("Features") }
            .let { lines -> lines.isNotEmpty() && lines.all { "asimdhp" in it.split(' ', '\t') } }
    } catch (_: Exception) {
        false
    }

    override fun onDestroy() {
        currentJob?.cancel()
        worker.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "com.yaara.image_upscaller"
    }
}
