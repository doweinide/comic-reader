package com.example.flutter_starter

import android.content.Context
import android.content.Intent
import android.content.ClipData
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_PICK_DIRECTORY = 7001
        private val comicSuffixes = listOf(
            ".zip", ".cbz", ".tar", ".cbt", ".pdf", ".rar", ".cbr", ".7z", ".cb7",
            ".epub", ".tgz", ".tbz", ".tbz2", ".txz", ".tar.gz", ".tar.bz2", ".tar.xz"
        )
    }

    private var syncBridge: SyncBackgroundBridge? = null
    private var saf: SafBridge? = null
    private var attachingExistingEngine = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        attachingExistingEngine = false
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val running = SyncBackgroundBridge.retained?.engine
        attachingExistingEngine = running != null
        return running ?: super.provideFlutterEngine(context)
    }

    override fun shouldRestoreAndSaveState(): Boolean =
        !attachingExistingEngine && super.shouldRestoreAndSaveState()

    override fun shouldDestroyEngineWithHost(): Boolean =
        syncBridge?.let { SyncBackgroundBridge.retained !== it } ?: super.shouldDestroyEngineWithHost()

    private var pendingPick: MethodChannel.Result? = null
    private var fileChannel: MethodChannel? = null
    private val pendingFiles = mutableListOf<Map<String, String>>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The sync service can retain this engine across Activity recreation.
        // Its Dart OCR queue must still receive the in-flight native response.
        if (!flutterEngine.plugins.has(PageOcrBridge::class.java)) {
            flutterEngine.plugins.add(PageOcrBridge())
        }
        if (!flutterEngine.plugins.has(ComicPdfPlugin::class.java)) {
            flutterEngine.plugins.add(ComicPdfPlugin())
        }
        syncBridge = SyncBackgroundBridge.attach(this, flutterEngine)
        saf = SafBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger).also {
            it.pickDirectory = ::pickDirectory
        }
        fileChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "comic_reader/files").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takePendingFiles" -> result.success(pendingFiles.toList())
                    "complete" -> {
                        val id = call.argument<String>("id")
                        val entry = pendingFiles.firstOrNull { it["id"] == id }
                        pendingFiles.removeAll { it["id"] == id }
                        entry?.get("path")?.takeIf { it.isNotEmpty() }?.let { path ->
                            // Only the staged copy is removed; never the sender's source.
                            File(path).parentFile?.deleteRecursively()
                        }
                        result.success(null)
                    }
                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (path == null) result.error("ARG", "missing path", null)
                        else shareFile(path, mime, result)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        receiveFiles(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pendingPick?.success(null)
        pendingPick = null
        saf?.pickDirectory = null
        saf = null
        fileChannel?.setMethodCallHandler(null)
        fileChannel = null
        syncBridge?.detach(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SyncBackgroundBridge.NOTIFICATION_REQUEST) {
            syncBridge?.notificationPermissionResult()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receiveFiles(intent)
    }

    @Suppress("DEPRECATION")
    private fun receiveFiles(source: Intent?) {
        if (source == null) return
        val uris: List<Uri> = when (source.action) {
            Intent.ACTION_VIEW -> listOfNotNull(source.data)
            Intent.ACTION_SEND -> listOfNotNull(source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE -> source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList()
            else -> emptyList()
        }.distinct()
        if (uris.isEmpty()) return
        Thread {
            val entries = uris.map { uri ->
                val id = UUID.randomUUID().toString()
                var directory: File? = null
                try {
                    require(uri.scheme == "content" || uri.scheme == "file") { "只支持本机漫画文件" }
                    val name = if (uri.scheme == "content") {
                        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                            if (cursor.moveToFirst()) cursor.getString(0) else null
                        }
                    } else File(uri.path ?: "").name
                    val fallback = when (source.type) {
                        "application/pdf" -> "comic.pdf"
                        "application/epub+zip" -> "comic.epub"
                        "application/x-rar", "application/vnd.rar", "application/x-rar-compressed",
                        "application/vnd.comicbook-rar", "application/x-cbr" -> "comic.cbr"
                        "application/x-7z-compressed", "application/x-cb7" -> "comic.cb7"
                        "application/x-tar", "application/x-cbt", "application/vnd.comicbook+tar" -> "comic.cbt"
                        "application/gzip", "application/x-gzip", "application/x-compressed-tar" -> "comic.tgz"
                        "application/x-bzip2", "application/x-bzip-compressed-tar" -> "comic.tbz2"
                        "application/x-xz", "application/x-xz-compressed-tar" -> "comic.txz"
                        else -> "comic.cbz"
                    }
                    val filename = (name ?: fallback).replace(Regex("[\\\\/:\\x00-\\x1f]"), "_").take(180)
                    require(comicSuffixes.any { filename.endsWith(it, true) }) { "请选择支持的漫画文件" }
                    directory = File(cacheDir, "incoming-open/$id").apply { mkdirs() }
                    val target = File(directory, filename)
                    contentResolver.openInputStream(uri)?.use { input ->
                        target.outputStream().use { output -> input.copyTo(output, 64 * 1024) }
                    } ?: throw IllegalStateException("文件没有访问权限")
                    mapOf("id" to id, "path" to target.absolutePath, "originalPath" to uri.toString())
                } catch (error: Exception) {
                    directory?.deleteRecursively()
                    mapOf("id" to id, "path" to "", "error" to "系统文件无法导入：${error.message}")
                }
            }
            runOnUiThread {
                pendingFiles.addAll(entries)
                fileChannel?.invokeMethod("filesChanged", null)
            }
        }.start()
    }

    private fun shareFile(path: String, mime: String, result: MethodChannel.Result) {
        Thread {
            try {
                val source = File(path)
                require(source.isFile) { "分享文件不存在" }
                val directory = File(cacheDir, "shared-pages").apply { mkdirs() }
                directory.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() > 24L * 60 * 60 * 1000 }?.forEach { it.delete() }
                val shared = File(directory, "${UUID.randomUUID()}-${source.name}")
                source.inputStream().use { input -> shared.outputStream().use { input.copyTo(it, 64 * 1024) } }
                val uri = FileProvider.getUriForFile(this, "$packageName.sharing", shared)
                runOnUiThread {
                    try {
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newUri(contentResolver, source.name, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(intent, "分享漫画页面"))
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("SHARE", "无法打开分享面板：${error.message}", null)
                    }
                }
            } catch (error: Exception) {
                runOnUiThread { result.error("SHARE", "无法分享页面：${error.message}", null) }
            }
        }.start()
    }

    // ---------------- 目录选择（ACTION_OPEN_DOCUMENT_TREE + 持久授权） ----------------

    private fun pickDirectory(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "已有目录选择进行中", null)
            return
        }
        pendingPick = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                // takePersistableUriPermission 需要声明 PERSISTABLE
                addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_DIRECTORY)
        } catch (e: Exception) {
            pendingPick = null
            result.error("PICK", "无法打开目录选择器: ${e.message}", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_DIRECTORY) return
        val result = pendingPick ?: return
        pendingPick = null

        val uri = data?.data
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            // 持久化授权（重启后仍可访问该目录树）
            contentResolver.takePersistableUriPermission(
                uri,
                data.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION),
            )
        } catch (_: SecurityException) {
            // 部分设备不支持 persistable，当次会话内仍可用
        }
        result.success(uri.toString())
    }
}
