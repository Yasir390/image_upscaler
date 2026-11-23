package com.yaara.image_upscaller.engine

import android.graphics.Bitmap
import kotlin.math.ceil
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Runs a super-resolution model over an image in overlapping tiles so that
 * memory stays bounded no matter how large the image is.
 *
 * Tiles are sized to split the image evenly (no mostly-empty edge tiles), and
 * each tile carries [pad] pixels of context on every side so seams don't show.
 * Pixels outside the image are filled by clamping to the edge, so every model
 * call uses the same window shape.
 */
class TiledUpscaler(
    private val model: OrtModel,
    private val maxTileCore: Int = 256,
    private val pad: Int = 10,
) {

    fun upscale(
        src: Bitmap,
        cancel: CancelToken,
        onProgress: (done: Int, total: Int) -> Unit,
    ): Bitmap {
        val w = src.width
        val h = src.height

        val coreX: Int
        val coreY: Int
        if (model.fixedWidth > 0) {
            coreX = model.fixedWidth - 2 * pad
            coreY = model.fixedHeight - 2 * pad
        } else {
            coreX = evenCore(w)
            coreY = evenCore(h)
        }
        val winW = coreX + 2 * pad
        val winH = coreY + 2 * pad

        val srcPx = IntArray(w * h)
        src.getPixels(srcPx, 0, w, 0, 0, w, h)

        val tilesX = ceil(w / coreX.toDouble()).toInt()
        val tilesY = ceil(h / coreY.toDouble()).toInt()
        val total = tilesX * tilesY
        val plane = winW * winH
        val input = FloatArray(3 * plane)

        var out: Bitmap? = null
        var scale = 0
        var corePx = IntArray(0)
        var done = 0

        for (ty in 0 until tilesY) {
            for (tx in 0 until tilesX) {
                cancel.throwIfCancelled()
                val x0 = tx * coreX
                val y0 = ty * coreY
                val cw = min(coreX, w - x0)
                val ch = min(coreY, h - y0)
                val wx = x0 - pad
                val wy = y0 - pad

                // Fill the window (RGB planes, 0..1), clamping at image edges.
                for (yy in 0 until winH) {
                    val sy = (wy + yy).coerceIn(0, h - 1) * w
                    val row = yy * winW
                    for (xx in 0 until winW) {
                        val p = srcPx[sy + (wx + xx).coerceIn(0, w - 1)]
                        val i = row + xx
                        input[i] = ((p shr 16) and 0xFF) * INV255
                        input[plane + i] = ((p shr 8) and 0xFF) * INV255
                        input[2 * plane + i] = (p and 0xFF) * INV255
                    }
                }

                val (res, shape) = model.run(input, 3, winH, winW)
                val ow = shape[3].toInt()
                if (out == null) {
                    scale = ow / winW
                    require(scale >= 1) { "Unexpected model output size $ow for input $winW" }
                    out = Bitmap.createBitmap(w * scale, h * scale, Bitmap.Config.ARGB_8888)
                    corePx = IntArray(coreX * scale * coreY * scale)
                }
                val oPlane = ow * shape[2].toInt()
                val outW = cw * scale
                val outH = ch * scale
                val off = pad * scale
                for (yy in 0 until outH) {
                    val srcRow = (yy + off) * ow + off
                    val dstRow = yy * outW
                    for (xx in 0 until outW) {
                        val i = srcRow + xx
                        corePx[dstRow + xx] = argb(res[i], res[oPlane + i], res[2 * oPlane + i])
                    }
                }
                out!!.setPixels(corePx, 0, outW, x0 * scale, y0 * scale, outW, outH)
                done++
                onProgress(done, total)
            }
        }
        return out!!
    }

    /**
     * Smallest tile size (multiple of 4, so x2 models' pixel-unshuffle works) that
     * covers [length] in as few tiles as [maxTileCore] allows.
     */
    private fun evenCore(length: Int): Int {
        val tiles = ceil(length / maxTileCore.toDouble()).toInt().coerceAtLeast(1)
        val core = ceil(length / tiles.toDouble()).toInt()
        return ((core + 3) / 4) * 4
    }

    companion object {
        private const val INV255 = 1f / 255f

        fun argb(r: Float, g: Float, b: Float): Int {
            val ri = (r * 255f).roundToInt().coerceIn(0, 255)
            val gi = (g * 255f).roundToInt().coerceIn(0, 255)
            val bi = (b * 255f).roundToInt().coerceIn(0, 255)
            return (0xFF shl 24) or (ri shl 16) or (gi shl 8) or bi
        }
    }
}
