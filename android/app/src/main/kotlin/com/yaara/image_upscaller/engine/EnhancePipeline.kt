package com.yaara.image_upscaller.engine

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Everything the Flutter side sends for one enhance job. */
data class EnhanceRequest(
    val inputPath: String,
    val outputPath: String,
    val format: String,              // "jpg" | "png"
    val jpegQuality: Int,
    val targetScale: Int,            // 1, 2, 4 or 8
    val upscaleModelPath: String?,   // primary SR model
    val upscaleModelScale: Int,      // native scale of the primary model (2 or 4)
    val secondPassModelPath: String?,// x2 model used to reach x8
    val faceModelPath: String?,
    val faceStrength: Float,
    val colorizeModelPath: String?,
    val useAccelerator: Boolean,
    val maxOutputLongSide: Int,      // final image long side cap (e.g. 4096); never upscale past it
) {
    companion object {
        fun fromMap(m: Map<*, *>) = EnhanceRequest(
            inputPath = m["inputPath"] as String,
            outputPath = m["outputPath"] as String,
            format = (m["format"] as? String) ?: "jpg",
            jpegQuality = (m["jpegQuality"] as? Number)?.toInt() ?: 95,
            targetScale = (m["targetScale"] as? Number)?.toInt() ?: 4,
            upscaleModelPath = m["upscaleModelPath"] as? String,
            upscaleModelScale = (m["upscaleModelScale"] as? Number)?.toInt() ?: 4,
            secondPassModelPath = m["secondPassModelPath"] as? String,
            faceModelPath = m["faceModelPath"] as? String,
            faceStrength = (m["faceStrength"] as? Number)?.toFloat() ?: 0.8f,
            colorizeModelPath = m["colorizeModelPath"] as? String,
            useAccelerator = (m["useAccelerator"] as? Boolean) ?: false,
            maxOutputLongSide = (m["maxOutputLongSide"] as? Number)?.toInt() ?: 4096,
        )
    }
}

/** Measured cost of one super-resolution pass, used by the app to estimate future jobs. */
data class PassTiming(val modelPath: String, val inputPixels: Long, val millis: Long)

data class EnhanceResult(
    val path: String,
    val width: Int,
    val height: Int,
    val faces: Int,
    val inputWidth: Int,
    val inputHeight: Int,
    val passes: List<PassTiming>,
    val faceMillis: Long,
)

fun interface ProgressListener {
    fun onProgress(stage: String, progress: Double, detail: String)
}

class EnhancePipeline(
    private val req: EnhanceRequest,
    private val cancel: CancelToken,
    private val listener: ProgressListener,
) {
    private data class Stage(val name: String, val weight: Double)

    private val stages = mutableListOf<Stage>()
    private var stageIndex = -1

    private val startedAt = System.currentTimeMillis()
    private var stageStartedAt = startedAt

    private fun begin(name: String) {
        logStageEnd()
        stageIndex = stages.indexOfFirst { it.name == name }
        stageStartedAt = System.currentTimeMillis()
        report(0.0, "")
    }

    private fun logStageEnd() {
        val prev = stages.getOrNull(stageIndex) ?: return
        Log.i(TAG, "stage '${prev.name}' took ${System.currentTimeMillis() - stageStartedAt} ms")
    }

    private fun report(fraction: Double, detail: String) {
        val total = stages.sumOf { it.weight }
        val before = stages.take(stageIndex).sumOf { it.weight }
        val w = stages.getOrNull(stageIndex)?.weight ?: 0.0
        listener.onProgress(stages.getOrNull(stageIndex)?.name ?: "", ((before + w * fraction) / total).coerceIn(0.0, 1.0), detail)
    }

    fun run(): EnhanceResult {
        // Smart output size: upscale by the requested factor, but never past the long-side cap.
        // A photo that is already about that size skips super-resolution entirely (faces /
        // colorize only), which is what makes big camera photos fast.
        val (srcW, srcH) = displaySize(req.inputPath)
        val srcLong = max(srcW, srcH).coerceAtLeast(1)
        val effScale = minOf(req.targetScale.toDouble(), req.maxOutputLongSide.toDouble() / srcLong)
        val upscaling = effScale >= MIN_UPSCALE && req.upscaleModelPath != null
        Log.i(TAG, "input ${srcW}x$srcH, requested x${req.targetScale}, effective x${"%.2f".format(effScale)}" +
            if (upscaling) "" else " -> no super-resolution")

        // Plan the passes. "internal" is the scale the models produce before resizing to the target.
        val passes = mutableListOf<Pair<String, Int>>()
        if (upscaling) {
            passes += req.upscaleModelPath!! to req.upscaleModelScale
            if (effScale > req.upscaleModelScale + 0.01) {
                passes += (req.secondPassModelPath ?: req.upscaleModelPath) to
                    (if (req.secondPassModelPath != null) 2 else req.upscaleModelScale)
            }
        }
        val internalScale = passes.fold(1) { acc, p -> acc * p.second }

        stages += Stage(STAGE_LOAD, 0.3)
        if (req.colorizeModelPath != null) stages += Stage(STAGE_COLOR, 1.0)
        if (req.faceModelPath != null) stages += Stage(STAGE_DETECT, 0.3)
        passes.forEachIndexed { i, _ -> stages += Stage(if (i == 0) STAGE_UPSCALE else STAGE_UPSCALE_2, if (i == 0) 6.0 else 8.0) }
        if (req.faceModelPath != null) stages += Stage(STAGE_FACES, 2.0)
        stages += Stage(STAGE_SAVE, 0.4)

        // 1. Decode (EXIF-aware), downscaled only if the models' output would not fit in memory.
        begin(STAGE_LOAD)
        val maxOut = heapPixelBudget()
        val maxIn = (maxOut / (internalScale.toLong() * internalScale)).coerceAtLeast(64L * 64)
        var image = decode(req.inputPath, maxIn)
        val inputW = image.width
        val inputH = image.height
        cancel.throwIfCancelled()

        // 2. Colorize at input resolution (chroma is smooth; luminance is kept as-is).
        req.colorizeModelPath?.let { path ->
            begin(STAGE_COLOR)
            OrtModel(path, req.useAccelerator).use { m ->
                val colored = Colorizer(m).colorize(image, cancel)
                image.recycle()
                image = colored
            }
        }

        // 3. Detect faces before upscaling (faster, same landmarks scaled later).
        var faces: List<FaceRestorer.FaceLandmarks> = emptyList()
        if (req.faceModelPath != null) {
            begin(STAGE_DETECT)
            faces = FaceRestorer.detect(image)
            report(1.0, "${faces.size} face(s)")
        }
        val baseW = image.width

        // 4. Super-resolution passes.
        val timings = mutableListOf<PassTiming>()
        passes.forEachIndexed { i, (path, _) ->
            cancel.throwIfCancelled()
            begin(if (i == 0) STAGE_UPSCALE else STAGE_UPSCALE_2)
            val t0 = System.currentTimeMillis()
            val pixels = image.width.toLong() * image.height
            OrtModel(path, req.useAccelerator).use { m ->
                val up = TiledUpscaler(m).upscale(image, cancel) { done, total ->
                    report(done.toDouble() / total, "Tile $done / $total")
                }
                image.recycle()
                image = up
            }
            timings += PassTiming(path, pixels, System.currentTimeMillis() - t0)
        }
        if (upscaling) {
            // Resize the model output to the exact target (scale request and long-side cap).
            val k = minOf(effScale * srcLong / max(inputW, inputH), internalScale.toDouble())
            val tw = (inputW * k).roundToInt().coerceAtLeast(1)
            val th = (inputH * k).roundToInt().coerceAtLeast(1)
            if (tw != image.width || th != image.height) {
                val down = Bitmap.createScaledBitmap(image, tw, th, true)
                if (down !== image) image.recycle()
                image = down
            }
        }

        // 5. Face restoration on the final-size image.
        var faceMillis = 0L
        if (req.faceModelPath != null && faces.isNotEmpty()) {
            begin(STAGE_FACES)
            val t0 = System.currentTimeMillis()
            if (!image.isMutable) {
                val copy = image.copy(Bitmap.Config.ARGB_8888, true)
                image.recycle()
                image = copy
            }
            OrtModel(req.faceModelPath, req.useAccelerator).use { m ->
                FaceRestorer(m).restore(
                    image, faces, image.width.toFloat() / baseW, req.faceStrength, cancel,
                ) { done, total -> report(done.toDouble() / total, "Face $done / $total") }
            }
            faceMillis = System.currentTimeMillis() - t0
        }

        // 6. Save.
        begin(STAGE_SAVE)
        cancel.throwIfCancelled()
        val out = File(req.outputPath)
        out.parentFile?.mkdirs()
        FileOutputStream(out).use { fos ->
            if (req.format == "png") image.compress(Bitmap.CompressFormat.PNG, 100, fos)
            else image.compress(Bitmap.CompressFormat.JPEG, req.jpegQuality.coerceIn(50, 100), fos)
        }
        val result = EnhanceResult(
            out.absolutePath, image.width, image.height, faces.size, inputW, inputH, timings, faceMillis,
        )
        image.recycle()
        report(1.0, "")
        logStageEnd()
        Log.i(TAG, "done ${inputW}x$inputH -> ${result.width}x${result.height}, faces=${result.faces}, " +
            "total ${System.currentTimeMillis() - startedAt} ms")
        return result
    }

    /** Largest model output (in pixels) the Java heap can hold safely. */
    private fun heapPixelBudget(): Long = (Runtime.getRuntime().maxMemory() * 0.28 / 4).toLong()

    /** Image size as displayed (EXIF rotation applied), without decoding pixels. */
    private fun displaySize(path: String): Pair<Int, Int> {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, o)
        val rotated = try {
            ExifInterface(path).rotationDegrees % 180 != 0
        } catch (_: Exception) {
            false
        }
        return if (rotated) o.outHeight to o.outWidth else o.outWidth to o.outHeight
    }

    private fun decode(path: String, maxPixels: Long): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "Unsupported or corrupt image" }
        var sample = 1
        while (bounds.outWidth.toLong() / (sample * 2) * (bounds.outHeight / (sample * 2)) >= maxPixels) sample *= 2
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inMutable = true
        }
        var bmp = BitmapFactory.decodeFile(path, opts) ?: error("Could not decode image")

        // Exact fit to the pixel budget.
        val px = bmp.width.toLong() * bmp.height
        if (px > maxPixels) {
            val k = sqrt(maxPixels.toDouble() / px)
            val scaled = Bitmap.createScaledBitmap(
                bmp, max(1, (bmp.width * k).roundToInt()), max(1, (bmp.height * k).roundToInt()), true,
            )
            if (scaled !== bmp) bmp.recycle()
            bmp = scaled
        }

        // Respect camera orientation.
        val orientation = try {
            ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { m.postRotate(90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_TRANSVERSE -> { m.postRotate(270f); m.postScale(-1f, 1f) }
        }
        if (!m.isIdentity) {
            val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            if (rotated !== bmp) bmp.recycle()
            bmp = rotated
        }
        if (bmp.config != Bitmap.Config.ARGB_8888 || !bmp.isMutable) {
            val c = bmp.copy(Bitmap.Config.ARGB_8888, true)
            bmp.recycle()
            bmp = c
        }
        return bmp
    }

    companion object {
        private const val TAG = "EnhancePipeline"

        /** Below this effective factor super-resolution is skipped (not worth minutes of work). */
        const val MIN_UPSCALE = 1.25
        const val STAGE_LOAD = "Preparing"
        const val STAGE_COLOR = "Colorizing"
        const val STAGE_DETECT = "Finding faces"
        const val STAGE_UPSCALE = "Upscaling"
        const val STAGE_UPSCALE_2 = "Upscaling (pass 2)"
        const val STAGE_FACES = "Restoring faces"
        const val STAGE_SAVE = "Saving"
    }
}
