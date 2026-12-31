package com.example.flutter_starter

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/** Engine-scoped so background transfers can count pages without an Activity. */
class ComicPdfPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel

    private lateinit var fullPages: ExecutorService
    private lateinit var previews: ExecutorService

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // PdfRenderer instances own their descriptors. Keep the page, bitmap
        // and encoding work on one worker per request, never sharing a handle.
        fullPages = Executors.newSingleThreadExecutor()
        previews = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "comic_reader/pdf")
        channel.setMethodCallHandler { call, result ->
            val interactive = when (call.method) {
                "pageSize" -> true
                "pageCount" -> call.argument<Boolean>("verify") != true
                "render" -> call.argument<Boolean>("preview") == true ||
                    (call.argument<Int>("maxEdge") ?: 2560) <= 512
                else -> false
            }
            val worker = if (interactive) previews else fullPages
            worker.execute { handle(call, result) }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            val file = File(requireNotNull(call.argument<String>("path")))
            val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            // PdfRenderer takes ownership only after successful construction.
            val renderer = try {
                PdfRenderer(descriptor)
            } catch (error: Throwable) {
                descriptor.close()
                throw error
            }
            renderer.use { pdf ->
                require(pdf.pageCount in 1..100000)
                when (call.method) {
                    "pageCount" -> {
                        val count = if (call.argument<Boolean>("verify") == true) pdf.pageCount else 1
                        for (i in 0 until count) {
                            pdf.openPage(i).use { require(it.width > 0 && it.height > 0) }
                        }
                        result.success(pdf.pageCount)
                    }
                    "render", "pageSize" -> {
                        val index = requireNotNull(call.argument<Int>("index"))
                        val edge = requireNotNull(call.argument<Int>("maxEdge"))
                        require(index in 0 until pdf.pageCount && edge in 1..2560)
                        val preview = call.argument<Boolean>("preview") == true
                        val data = pdf.openPage(index).use { page ->
                            require(page.width > 0 && page.height > 0)
                            val scale = edge.toDouble() / maxOf(page.width, page.height)
                            val width = (page.width * scale).roundToInt().coerceAtLeast(1)
                            val height = (page.height * scale).roundToInt().coerceAtLeast(1)
                            if (call.method == "pageSize") listOf(width, height)
                            else render(page, width, height, preview)
                        }
                        result.success(data)
                    }
                    else -> result.notImplemented()
                }
            }
        } catch (_: SecurityException) {
            result.error("locked", null, null)
        } catch (_: Exception) {
            result.error("invalid", null, null)
        }
    }

    private fun render(page: PdfRenderer.Page, width: Int, height: Int, preview: Boolean): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            return ByteArrayOutputStream().use {
                val format = if (preview) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
                check(bitmap.compress(format, if (preview) 88 else 100, it))
                it.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        previews.shutdownNow()
        fullPages.shutdownNow()
    }
}
