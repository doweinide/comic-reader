package com.example.flutter_starter

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Matrix
import android.graphics.Rect
import android.media.ExifInterface
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.dynamite.DynamiteModule
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors

private const val MAX_WHOLE_PAGE_PIXELS = 32L * 1024 * 1024
// ML Kit 19.1 reports both module initialization and per-image inference as INTERNAL.
private val engineInitializationMessages = listOf(
    "Failed to load text module",
    "Failed to create text recognizer",
    "Failed to init text recognizer",
    "Failed to initialize detector",
    "Failed to initiate native asset manager",
)

internal fun ocrFailureCode(sdkCode: Int?, causes: List<Throwable>, creatingRecognizer: Boolean): String {
    if (creatingRecognizer || causes.any { it is LinkageError || it is DynamiteModule.LoadingException }) {
        return "OCR_UNAVAILABLE"
    }
    return when (sdkCode) {
        MlKitException.UNAVAILABLE, MlKitException.MODEL_INCOMPATIBLE_WITH_TFLITE,
        MlKitException.MODEL_HASH_MISMATCH -> "OCR_UNAVAILABLE"
        MlKitException.INTERNAL -> if (causes.any { error ->
            engineInitializationMessages.any { error.message?.startsWith(it) == true }
        }) "OCR_UNAVAILABLE" else "OCR_ENGINE"
        else -> "OCR_PAGE"
    }
}

/** Validate the upright page before allocating any bitmap. Larger strips must use regions. */
internal fun useOcrTiles(width: Int, height: Int): Boolean {
    require(width > 0 && height > 0) { "图片格式无法解码" }
    val strip = height > 3072 && height.toLong() >= 3L * width
    val limit = if (strip) 128L * 1024 * 1024 else MAX_WHOLE_PAGE_PIXELS
    require(maxOf(width, height) <= 65535 && width.toLong() * height <= limit) {
        "此页超过文字识别的像素限制"
    }
    return strip
}

internal class PageOcrBridge : FlutterPlugin {
    private lateinit var channel: MethodChannel
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var recognizer: TextRecognizer? = null // Only accessed on worker.
    private var busy = false
    private var closed = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "comic_reader/page_ocr")
        channel.setMethodCallHandler { call, result ->
            if (call.method != "recognize") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val bytes = call.argument<ByteArray>("bytes")
            if (bytes == null || bytes.isEmpty() || bytes.size > 48 * 1024 * 1024) {
                result.error("OCR_PAGE", "页面为空或超过文字识别的大小限制", null)
                return@setMethodCallHandler
            }
            if (busy) {
                result.error("OCR_BUSY", "正在识别另一页", null)
                return@setMethodCallHandler
            }
            val withBounds = call.argument<Boolean>("withBounds") == true
            busy = true
            worker.execute {
                fun reply(action: () -> Unit) = main.post {
                    busy = false
                    if (!closed) action()
                }
                var creatingRecognizer = recognizer == null
                fun fail(failure: Throwable) {
                    val error = if (failure is ExecutionException) failure.cause ?: failure else failure
                    val causes = generateSequence(error) { it.cause }.take(8).toList()
                    val sdkCode = causes.filterIsInstance<MlKitException>().firstOrNull()?.errorCode
                    val code = ocrFailureCode(sdkCode, causes, creatingRecognizer)
                    if (code == "OCR_UNAVAILABLE") releaseRecognizer()
                    val detail = causes.mapNotNull { it.localizedMessage?.takeIf(String::isNotBlank) }
                        .distinct().joinToString(" · ").take(240)
                    val reason = when (code) {
                        "OCR_UNAVAILABLE" -> "应用内文字识别引擎未能启动"
                        "OCR_ENGINE" -> "应用内文字识别引擎执行失败"
                        else -> "无法识别此页文字"
                    }
                    val message = listOfNotNull(reason, sdkCode?.let { "ML Kit $it" }, detail.ifBlank { null })
                        .joinToString(" · ")
                    reply { result.error(code, message, null) }
                }
                try {
                    val engine = recognizer ?: TextRecognition.getClient(
                        ChineseTextRecognizerOptions.Builder().build(),
                    ).also { recognizer = it }
                    creatingRecognizer = false
                    val text = recognizePage(bytes, engine, withBounds)
                    reply { result.success(text) }
                } catch (failure: Exception) {
                    fail(failure)
                } catch (_: OutOfMemoryError) {
                    reply { result.error("OCR_PAGE", "此页超过设备可用图像内存", null) }
                } catch (failure: LinkageError) {
                    fail(failure)
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        closed = true
        channel.setMethodCallHandler(null)
        worker.execute { releaseRecognizer() }
        worker.shutdown()
    }

    private fun releaseRecognizer() {
        val previous = recognizer ?: return
        // An explicit retry should create a fresh detector even if cleanup fails.
        recognizer = null
        try {
            previous.close()
        } catch (failure: RuntimeException) {
            Log.w("ComicOCR", "Could not release the previous recognizer", failure)
        } catch (failure: LinkageError) {
            Log.w("ComicOCR", "Could not unload the previous recognizer", failure)
        }
    }

    @Suppress("DEPRECATION") // Byte-array region decoder supports the app's API 24 minimum.
    private fun recognizePage(bytes: ByteArray, engine: TextRecognizer, withBounds: Boolean): Any {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val rawWidth = bounds.outWidth
        val rawHeight = bounds.outHeight
        val orientation = try {
            bytes.inputStream().use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }
        } catch (_: IOException) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val swapsAxes = orientation in ExifInterface.ORIENTATION_TRANSPOSE..ExifInterface.ORIENTATION_ROTATE_270
        val width = if (swapsAxes) rawHeight else rawWidth
        val height = if (swapsAxes) rawWidth else rawHeight

        // Keep lettering legible on long strips. Overlap gives the recognizer
        // context at each seam; assign each line to the tile containing its centre.
        if (useOcrTiles(width, height)) {
            val decoder = try {
                BitmapRegionDecoder.newInstance(bytes, 0, bytes.size, false)
            } catch (_: IOException) {
                null
            }
            if (decoder != null) {
                try {
                    val lines = mutableListOf<Map<String, Any>>()
                    for (start in 0 until height step 2048) {
                        val end = minOf(start + 2048, height)
                        val top = maxOf(start - 128, 0)
                        val bottom = minOf(end + 128, height)
                        val options = sampleOptions(width, bottom - top)
                        // BitmapRegionDecoder addresses the encoded axes, even on a rotated page.
                        val region = when (orientation) {
                            ExifInterface.ORIENTATION_ROTATE_180, ExifInterface.ORIENTATION_FLIP_VERTICAL ->
                                Rect(0, height - bottom, rawWidth, height - top)
                            ExifInterface.ORIENTATION_TRANSPOSE, ExifInterface.ORIENTATION_ROTATE_90 ->
                                Rect(top, 0, bottom, rawHeight)
                            ExifInterface.ORIENTATION_TRANSVERSE, ExifInterface.ORIENTATION_ROTATE_270 ->
                                Rect(height - bottom, 0, height - top, rawHeight)
                            else -> Rect(0, top, rawWidth, bottom)
                        }
                        val tile = decoder.decodeRegion(region, options)
                            ?: throw IllegalArgumentException("无法解码条漫分区")
                        recognizeBitmap(tile, orientation, engine) { image, text ->
                            for (block in text.textBlocks) {
                                for (line in block.lines) {
                                    pageLine(line, image, top, bottom, height, start, end)?.let(lines::add)
                                }
                            }
                        }
                    }
                    return if (withBounds) lines else lines.joinToString("\n") { it.getValue("text").toString() }
                } finally {
                    decoder.recycle()
                }
            }
        }

        // Large strips are read tile by tile above. Keep the whole-image
        // fallback bounded for codecs that cannot decode a region.
        require(width.toLong() * height <= MAX_WHOLE_PAGE_PIXELS) { "无法分区解码此长图" }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, sampleOptions(width, height))
            ?: throw IllegalArgumentException("无法解码漫画页")
        return recognizeBitmap(bitmap, orientation, engine) { image, text ->
            if (!withBounds) text.text else text.textBlocks.flatMap { block ->
                block.lines.mapNotNull { pageLine(it, image, 0, height, height, 0, height) }
            }
        }
    }

    private fun <T> recognizeBitmap(
        raw: Bitmap,
        orientation: Int,
        engine: TextRecognizer,
        collect: (Bitmap, Text) -> T,
    ): T {
        try {
            val image = orientBitmap(raw, orientation)
            try {
                return collect(image, Tasks.await(engine.process(InputImage.fromBitmap(image, 0))))
            } finally {
                if (image !== raw) image.recycle()
            }
        } finally {
            raw.recycle()
        }
    }

    private fun pageLine(
        line: Text.Line,
        tile: Bitmap,
        top: Int,
        bottom: Int,
        pageHeight: Int,
        start: Int,
        end: Int,
    ): Map<String, Any>? {
        val box = line.boundingBox ?: return mapOf("text" to line.text)
        val left = box.left.coerceIn(0, tile.width)
        val right = box.right.coerceIn(0, tile.width)
        val y = box.top.coerceIn(0, tile.height)
        val lower = box.bottom.coerceIn(0, tile.height)
        if (right <= left || lower <= y) return mapOf("text" to line.text)
        val scaleY = (bottom - top).toDouble() / tile.height
        val center = top + (y + lower) * 0.5 * scaleY
        if (center < start || center >= end) return null
        return mapOf(
            "text" to line.text,
            "x" to left.toDouble() / tile.width,
            "y" to (top + y * scaleY) / pageHeight,
            "w" to (right - left).toDouble() / tile.width,
            "h" to (lower - y) * scaleY / pageHeight,
        )
    }

    private fun orientBitmap(raw: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE, ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.setRotate(90f)
                if (orientation == ExifInterface.ORIENTATION_TRANSPOSE) {
                    matrix.postScale(-1f, 1f)
                } else {
                    matrix.postScale(1f, -1f)
                }
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.setRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.setRotate(-90f)
            else -> return raw
        }
        return Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, false)
    }

    private fun sampleOptions(width: Int, height: Int): BitmapFactory.Options {
        var sample = 1
        while (width.toLong() * height / sample / sample > 8L * 1024 * 1024 ||
            maxOf(width, height) / sample > 4096
        ) {
            sample *= 2
        }
        return BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
    }
}
