package com.yaara.image_upscaller.engine

import android.graphics.Bitmap
import kotlin.math.cbrt
import kotlin.math.pow

/**
 * Colorizes a photo with DDColor. The model sees a 512x512 grayscale copy and
 * predicts the Lab "ab" chroma channels. The chroma is upsampled and combined
 * with the full-resolution lightness, so no detail is lost.
 */
class Colorizer(private val model: OrtModel) {

    fun colorize(src: Bitmap, cancel: CancelToken): Bitmap {
        val w = src.width
        val h = src.height
        val size = if (model.fixedWidth > 0) model.fixedWidth else 512
        val px = IntArray(w * h)
        src.getPixels(px, 0, w, 0, 0, w, h)

        // Full-resolution lightness (CIE L*), and linear luminance Y for the model input.
        val lum = FloatArray(w * h)
        for (i in px.indices) {
            val p = px[i]
            lum[i] = luminance(p)
        }
        cancel.throwIfCancelled()

        // Model input: grayscale (Lab with a=b=0 -> sRGB gray), resized to size x size.
        val small = Bitmap.createScaledBitmap(src, size, size, true)
        val sp = IntArray(size * size)
        small.getPixels(sp, 0, size, 0, 0, size, size)
        if (small !== src) small.recycle()
        val plane = size * size
        val input = FloatArray(3 * plane)
        for (i in 0 until plane) {
            val g = linearToSrgb(luminance(sp[i]))
            input[i] = g; input[plane + i] = g; input[2 * plane + i] = g
        }

        val (ab, _) = model.run(input, 3, size, size)
        cancel.throwIfCancelled()

        // Bilinear-upsample ab to full size and convert Lab -> sRGB.
        val out = IntArray(w * h)
        val sx = size.toFloat() / w
        val sy = size.toFloat() / h
        for (y in 0 until h) {
            val fy = ((y + 0.5f) * sy - 0.5f).coerceIn(0f, (size - 1).toFloat())
            val y0 = fy.toInt(); val y1 = minOf(y0 + 1, size - 1); val ty = fy - y0
            for (x in 0 until w) {
                val fx = ((x + 0.5f) * sx - 0.5f).coerceIn(0f, (size - 1).toFloat())
                val x0 = fx.toInt(); val x1 = minOf(x0 + 1, size - 1); val tx = fx - x0
                val a = bilerp(ab, 0, x0, x1, y0, y1, tx, ty, size)
                val b = bilerp(ab, plane, x0, x1, y0, y1, tx, ty, size)
                val i = y * w + x
                out[i] = labToArgb(yToL(lum[i]), a, b)
            }
            if (y % 256 == 0) cancel.throwIfCancelled()
        }
        val result = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        result.setPixels(out, 0, w, 0, 0, w, h)
        return result
    }

    private fun bilerp(d: FloatArray, off: Int, x0: Int, x1: Int, y0: Int, y1: Int, tx: Float, ty: Float, s: Int): Float {
        val a = d[off + y0 * s + x0] * (1 - tx) + d[off + y0 * s + x1] * tx
        val b = d[off + y1 * s + x0] * (1 - tx) + d[off + y1 * s + x1] * tx
        return a * (1 - ty) + b * ty
    }

    companion object {
        private val SRGB_TO_LINEAR = FloatArray(256) { i ->
            val c = i / 255f
            if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).pow(2.4f)
        }
        private const val XN = 0.950456f
        private const val ZN = 1.088754f

        /** Linear relative luminance Y (0..1). */
        fun luminance(p: Int): Float {
            val r = SRGB_TO_LINEAR[(p shr 16) and 0xFF]
            val g = SRGB_TO_LINEAR[(p shr 8) and 0xFF]
            val b = SRGB_TO_LINEAR[p and 0xFF]
            return 0.212671f * r + 0.715160f * g + 0.072169f * b
        }

        fun linearToSrgb(c: Float): Float {
            val v = c.coerceIn(0f, 1f)
            return if (v <= 0.0031308f) v * 12.92f else 1.055f * v.pow(1f / 2.4f) - 0.055f
        }

        private fun f(t: Float) = if (t > 0.008856f) cbrt(t) else 7.787f * t + 16f / 116f
        private fun fInv(t: Float) = if (t > 0.206893f) t * t * t else (t - 16f / 116f) / 7.787f

        fun yToL(y: Float): Float = 116f * f(y) - 16f

        fun labToArgb(l: Float, a: Float, b: Float): Int {
            val fy = (l + 16f) / 116f
            val fx = fy + a / 500f
            val fz = fy - b / 200f
            val x = XN * fInv(fx)
            val y = fInv(fy)
            val z = ZN * fInv(fz)
            val rl = 3.240479f * x - 1.537150f * y - 0.498535f * z
            val gl = -0.969256f * x + 1.875991f * y + 0.041556f * z
            val bl = 0.055648f * x - 0.204043f * y + 1.057311f * z
            return TiledUpscaler.argb(linearToSrgb(rl), linearToSrgb(gl), linearToSrgb(bl))
        }
    }
}
