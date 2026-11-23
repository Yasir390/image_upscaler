package com.yaara.image_upscaller.engine

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PointF
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Detects faces (ML Kit, on-device), aligns each one to the FFHQ 512x512
 * template, restores it with GFPGAN and pastes it back with a feathered mask.
 */
class FaceRestorer(private val model: OrtModel) {

    /** Five landmarks per face: left eye, right eye, nose, mouth left, mouth right (image coords). */
    data class FaceLandmarks(val points: List<PointF>)

    companion object {
        private const val SIZE = 512
        private const val MAX_FACES = 12

        // FFHQ 512 alignment template (same as GFPGAN / facexlib).
        private val TEMPLATE = arrayOf(
            floatArrayOf(192.98138f, 239.94708f),
            floatArrayOf(318.90277f, 240.19360f),
            floatArrayOf(256.63416f, 314.01935f),
            floatArrayOf(201.26117f, 371.41043f),
            floatArrayOf(313.08905f, 371.15118f),
        )

        /** Detects faces on [image]. Detection runs on a downscaled copy for speed. */
        fun detect(image: Bitmap): List<FaceLandmarks> {
            val maxSide = 1024 // faces of 4% of the frame are still ~40 px here; 12 MP photos detect fast
            val longest = max(image.width, image.height)
            val k = if (longest > maxSide) maxSide.toFloat() / longest else 1f
            val det = if (k < 1f) {
                Bitmap.createScaledBitmap(image, (image.width * k).roundToInt(), (image.height * k).roundToInt(), true)
            } else image

            val detector = FaceDetection.getClient(
                FaceDetectorOptions.Builder()
                    .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                    .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                    .setMinFaceSize(0.04f)
                    .build()
            )
            try {
                val faces = Tasks.await(detector.process(InputImage.fromBitmap(det, 0)))
                return faces
                    .sortedByDescending { it.boundingBox.width() * it.boundingBox.height() }
                    .take(MAX_FACES)
                    .mapNotNull { face ->
                        val le = face.getLandmark(FaceLandmark.LEFT_EYE)?.position
                        val re = face.getLandmark(FaceLandmark.RIGHT_EYE)?.position
                        val nose = face.getLandmark(FaceLandmark.NOSE_BASE)?.position
                        val ml = face.getLandmark(FaceLandmark.MOUTH_LEFT)?.position
                        val mr = face.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position
                        if (le == null || re == null || nose == null || ml == null || mr == null) return@mapNotNull null
                        // Order by image x so the points match the template (image-left first).
                        val eyes = listOf(le, re).sortedBy { it.x }
                        val mouth = listOf(ml, mr).sortedBy { it.x }
                        FaceLandmarks(
                            listOf(eyes[0], eyes[1], nose, mouth[0], mouth[1]).map { PointF(it.x / k, it.y / k) }
                        )
                    }
            } finally {
                detector.close()
                if (det !== image) det.recycle()
            }
        }
    }

    /**
     * Restores every face on [image] in place.
     * @param scale factor between the coordinates in [faces] and [image].
     * @param strength 0..1 blend between the original crop and the restored face.
     */
    fun restore(
        image: Bitmap,
        faces: List<FaceLandmarks>,
        scale: Float,
        strength: Float,
        cancel: CancelToken,
        onProgress: (done: Int, total: Int) -> Unit,
    ) {
        val canvas = Canvas(image)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        val crop = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val cropCanvas = Canvas(crop)
        val px = IntArray(SIZE * SIZE)
        val input = FloatArray(3 * SIZE * SIZE)
        val mask = featherMask()
        val plane = SIZE * SIZE

        faces.forEachIndexed { index, face ->
            cancel.throwIfCancelled()
            val pts = face.points.map { PointF(it.x * scale, it.y * scale) }
            val m = similarity(pts) // image -> template

            // 1. Warp the face into a 512x512 aligned crop.
            crop.eraseColor(0xFF000000.toInt())
            cropCanvas.drawBitmap(image, m, paint)
            crop.getPixels(px, 0, SIZE, 0, 0, SIZE, SIZE)
            for (i in 0 until plane) {
                val p = px[i]
                input[i] = ((p shr 16) and 0xFF) / 127.5f - 1f
                input[plane + i] = ((p shr 8) and 0xFF) / 127.5f - 1f
                input[2 * plane + i] = (p and 0xFF) / 127.5f - 1f
            }

            // 2. Restore with GFPGAN ([-1, 1] in and out).
            val (out, _) = model.run(input, 3, SIZE, SIZE)
            val s = strength.coerceIn(0f, 1f)
            for (i in 0 until plane) {
                val o = px[i]
                val r = blend((o shr 16) and 0xFF, out[i], s)
                val g = blend((o shr 8) and 0xFF, out[plane + i], s)
                val b = blend(o and 0xFF, out[2 * plane + i], s)
                val a = mask[i]
                px[i] = (a shl 24) or (r shl 16) or (g shl 8) or b
            }
            crop.setPixels(px, 0, SIZE, 0, 0, SIZE, SIZE)

            // 3. Paste back with the inverse transform; alpha feathers the seams.
            val inv = Matrix()
            if (m.invert(inv)) canvas.drawBitmap(crop, inv, paint)
            onProgress(index + 1, faces.size)
        }
        crop.recycle()
    }

    private fun blend(orig: Int, restored: Float, s: Float): Int {
        val v = ((restored.coerceIn(-1f, 1f) + 1f) * 127.5f)
        return (v * s + orig * (1f - s)).roundToInt().coerceIn(0, 255)
    }

    /** Alpha mask: opaque in the middle, smooth fade near the crop border. */
    private fun featherMask(): IntArray {
        val inset = 20f
        val fade = 60f
        return IntArray(SIZE * SIZE) { i ->
            val x = i % SIZE
            val y = i / SIZE
            val d = min(min(x, y), min(SIZE - 1 - x, SIZE - 1 - y)).toFloat()
            val t = ((d - inset) / fade).coerceIn(0f, 1f)
            (t * t * (3 - 2 * t) * 255f).roundToInt() // smoothstep
        }
    }

    /** Least-squares similarity transform (rotation + uniform scale + translation) from [src] to TEMPLATE. */
    private fun similarity(src: List<PointF>): Matrix {
        val n = src.size
        var sx = 0f; var sy = 0f; var dx = 0f; var dy = 0f
        for (i in 0 until n) {
            sx += src[i].x; sy += src[i].y
            dx += TEMPLATE[i][0]; dy += TEMPLATE[i][1]
        }
        sx /= n; sy /= n; dx /= n; dy /= n
        var a = 0f; var b = 0f; var norm = 0f
        for (i in 0 until n) {
            val px = src[i].x - sx
            val py = src[i].y - sy
            val qx = TEMPLATE[i][0] - dx
            val qy = TEMPLATE[i][1] - dy
            a += px * qx + py * qy
            b += px * qy - py * qx
            norm += px * px + py * py
        }
        if (norm < 1e-6f) norm = 1e-6f
        a /= norm
        b /= norm
        // [a -b; b a] maps centered src to centered dst.
        val tx = dx - (a * sx - b * sy)
        val ty = dy - (b * sx + a * sy)
        return Matrix().apply {
            setValues(floatArrayOf(a, -b, tx, b, a, ty, 0f, 0f, 1f))
        }
    }
}
