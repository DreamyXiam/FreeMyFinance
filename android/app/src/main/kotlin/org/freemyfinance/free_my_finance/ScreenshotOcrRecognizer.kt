package org.freemyfinance.free_my_finance

import android.content.Context
import android.graphics.BitmapFactory
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import java.io.File
import java.util.concurrent.TimeUnit

object ScreenshotOcrRecognizer {
    private const val TAG = "FreeMyFinanceOCR"

    private data class OcrBox(val top: Int, val bottom: Int, val left: Int, val text: String)

    fun recognizeLines(context: Context, imagePath: String): List<String> {
        val file = File(imagePath)
        if (!file.exists() || !file.isFile || file.length() <= 0L) {
            throw IllegalArgumentException("截图文件不存在")
        }

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw IllegalArgumentException("无法解码截图图片")
        }

        var sampleSize = 1
        while (bounds.outWidth / sampleSize > 2160 || bounds.outHeight / sampleSize > 4800) {
            sampleSize *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val bitmap = BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
            ?: throw IllegalArgumentException("图片解码失败")

        val recognizer = TextRecognition.getClient(
            ChineseTextRecognizerOptions.Builder().build()
        )
        return try {
            val image = InputImage.fromBitmap(bitmap, 0)
            val result = Tasks.await(recognizer.process(image), 25, TimeUnit.SECONDS)
            val boxes = mutableListOf<OcrBox>()
            for (block in result.textBlocks) {
                for (line in block.lines) {
                    val text = line.text.trim()
                    if (text.isEmpty()) continue
                    val box = line.boundingBox
                    val top = box?.top ?: 0
                    val bottom = box?.bottom ?: (top + 30)
                    val left = box?.left ?: 0
                    boxes.add(OcrBox(top, bottom, left, text))
                }
            }
            boxes.sortWith(compareBy<OcrBox> { it.top }.thenBy { it.left })

            // Group boxes that sit on the same visual row (e.g. left label + right value in WeChat/Alipay tables).
            val rows = mutableListOf<MutableList<OcrBox>>()
            for (box in boxes) {
                val centerY = (box.top + box.bottom) / 2
                val targetRow = rows.lastOrNull()?.takeIf { row ->
                    val ref = row.first()
                    val refCenterY = (ref.top + ref.bottom) / 2
                    val tolerance = maxOf(18, (ref.bottom - ref.top) * 2 / 3)
                    kotlin.math.abs(centerY - refCenterY) <= tolerance
                }
                if (targetRow != null) {
                    targetRow.add(box)
                } else {
                    rows.add(mutableListOf(box))
                }
            }

            val lines = rows.map { row ->
                row.sortBy { it.left }
                row.joinToString(" ") { it.text }
            }
            AutoCaptureStore.logDebug(context, "本地OCR成功：提取 ${lines.size} 行文本")
            lines
        } catch (error: Exception) {
            Log.e(TAG, "Local OCR failed", error)
            val cause = error.cause ?: error
            AutoCaptureStore.logDebug(context, "本地OCR异常：${cause.javaClass.simpleName}: ${cause.message}")
            throw cause
        } finally {
            recognizer.close()
            if (!bitmap.isRecycled) bitmap.recycle()
        }
    }
}
