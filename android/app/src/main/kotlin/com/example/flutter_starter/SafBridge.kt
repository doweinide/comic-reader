package com.example.flutter_starter

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.FileInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.DigestInputStream
import java.security.MessageDigest

/** SAF reads use the application context so an active transfer can outlive the Activity. */
internal class SafBridge(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "comic_reader/saf")
    private val main = Handler(Looper.getMainLooper())
    var pickDirectory: ((MethodChannel.Result) -> Unit)? = null

    private data class SafTarget(
        val treeUri: Uri,
        val documentId: String,
    )

    companion object {
        private val PROJECTION = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickDirectory" -> pickDirectory?.invoke(result) ?: result.error("NO_ACTIVITY", "请在应用内选择目录", null)
                "stat" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else {
                        try {
                            result.success(stat(uri))
                        } catch (e: Exception) {
                            result.error("STAT", "获取信息失败: ${e.message}", null)
                        }
                    }
                }
                "list" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else {
                        try {
                            result.success(list(uri))
                        } catch (e: Exception) {
                            result.error("LIST", "读取目录失败: ${e.message}", null)
                        }
                    }
                }
                "readFile" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else readFile(uri, result)
                }
                "deleteSource" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else Thread {
                        try {
                            val target = resolve(uri)
                            val document = DocumentsContract.buildDocumentUriUsingTree(target.treeUri, target.documentId)
                            check(DocumentsContract.deleteDocument(context.contentResolver, document)) {
                                "文件提供方拒绝删除"
                            }
                            main.post { result.success(null) }
                        } catch (e: SecurityException) {
                            main.post { result.error("PERMISSION", "请在漫画来源的目录设置中重新授权读写，再重试删除", null) }
                        } catch (e: Exception) {
                            main.post { result.error("DELETE", "删除来源失败: ${e.message}", null) }
                        }
                    }.start()
                }
                "cacheFile" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else Thread {
                        try {
                            val path = cacheFile(uri)
                            main.post { result.success(path) }
                        } catch (e: Exception) {
                            main.post {
                                result.error("CACHE", "缓存失败: ${e.message}", null)
                            }
                        }
                    }.start()
                }
                "hashFile" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else Thread {
                        try {
                            val digest = MessageDigest.getInstance("SHA-256")
                            cacheFile(uri, contentDigest = digest)
                            val hash = digest.digest().joinToString("") { "%02x".format(it) }
                            main.post { result.success(hash) }
                        } catch (e: Exception) {
                            main.post {
                                result.error("HASH", "内容校验失败: ${e.message}", null)
                            }
                        }
                    }.start()
                }
                "sampleHashFile" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) result.error("ARG", "missing uri", null)
                    else Thread {
                        try {
                            val hash = sampleHashFile(uri)
                            main.post { result.success(hash) }
                        } catch (e: Exception) {
                            main.post {
                                result.error("HASH", "内容抽样失败: " + e.message, null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---------------- SAF 查询 ----------------

    /// 使用 DocumentsContract 官方 API 解析 tree/document id，
    /// 避免手动拆 URI 时把 `%2F`、中文、日文等路径解码坏。
    private fun resolve(uriString: String): SafTarget {
        val uri = Uri.parse(uriString)
        val authority = uri.authority
            ?: throw IllegalArgumentException("无效的 SAF Uri: $uriString")
        val treeDocumentId = DocumentsContract.getTreeDocumentId(uri)
        val documentId = if (DocumentsContract.isDocumentUri(context, uri)) {
            DocumentsContract.getDocumentId(uri)
        } else if (DocumentsContract.isTreeUri(uri)) {
            treeDocumentId
        } else {
            throw IllegalArgumentException("不是可访问的文档 Uri: $uriString")
        }
        val treeUri = DocumentsContract.buildTreeDocumentUri(authority, treeDocumentId)
        return SafTarget(treeUri, documentId)
    }

    private fun stat(uriString: String): Map<String, Any?>? {
        val target = resolve(uriString)
        val docUri = DocumentsContract.buildDocumentUriUsingTree(
            target.treeUri,
            target.documentId,
        )
        context.contentResolver.query(
            docUri, PROJECTION, null, null, null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) return rowToMap(target.treeUri, cursor)
        }
        return null
    }

    private fun list(uriString: String): List<Map<String, Any?>> {
        val target = resolve(uriString)
        val childrenUri =
            DocumentsContract.buildChildDocumentsUriUsingTree(
                target.treeUri,
                target.documentId,
            )
        val rows = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(
            childrenUri, PROJECTION, null, null, null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                rows.add(rowToMap(target.treeUri, cursor))
            }
        } ?: throw IllegalStateException("无法读取目录: $uriString")
        // 名称稳定排序（Dart 侧再做自然排序）
        rows.sortBy { it["name"] as? String ?: "" }
        return rows
    }

    private fun rowToMap(
        treeUri: Uri,
        cursor: android.database.Cursor,
    ): Map<String, Any?> {
        val docId = cursor.getString(0)
        val name = cursor.getString(1) ?: ""
        val mime = cursor.getString(2) ?: ""
        val size = cursor.getLong(3)
        val lastModified = cursor.getLong(4)
        val childUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        return mapOf(
            "name" to name,
            "isDirectory" to (mime == DocumentsContract.Document.MIME_TYPE_DIR),
            "size" to size,
            "lastModified" to lastModified,
            "uri" to childUri.toString(),
        )
    }

    // ---------------- 读取 ----------------

    private fun readFile(uriString: String, result: MethodChannel.Result) {
        Thread {
            try {
                val bytes = context.contentResolver.openInputStream(Uri.parse(uriString))
                    ?.use { it.readBytes() }
                    ?: throw IllegalStateException("无法打开文件: $uriString")
                main.post { result.success(bytes) }
            } catch (e: Exception) {
                main.post {
                    result.error("READ", "读取失败: ${e.message}", null)
                }
            }
        }.start()
    }

    /// 大文件（ZIP/CBZ）拷贝到应用缓存目录，返回本地路径（随机读友好）
    /// 以 uri+size+lastModified 摘要去重，重复打开零拷贝。
    private fun cacheFile(uriString: String, contentDigest: MessageDigest? = null): String {
        val info = stat(uriString)
            ?: throw IllegalStateException("文件不存在: $uriString")
        val size = (info["size"] as? Long) ?: 0L
        val lastModified = (info["lastModified"] as? Long) ?: 0L
        val digest = MessageDigest.getInstance("MD5")
            .digest("$uriString|$size|$lastModified".toByteArray())
            .joinToString("") { "%02x".format(it) }
        val ext = (info["name"] as? String ?: "")
            .substringAfterLast('.', "bin")
        val dir = File(context.cacheDir, "saf").apply { mkdirs() }
        val target = File(dir, "$digest.$ext")

        // 已缓存且大小一致 → 直接复用
        if (contentDigest == null && target.exists() && target.length() == size) return target.absolutePath

        // 独立临时文件避免并发 Hash/随机读共用 .tmp；Android 同一文件系统
        // rename 原子替换缓存，旧阅读句柄仍有效，不先删除正在使用的快照。
        val tmp = File.createTempFile("$digest-", ".tmp", dir)
        try {
            context.contentResolver.openInputStream(Uri.parse(uriString))?.use { input ->
                // Hash the exact provider bytes as they are written to the new snapshot.
                val source = if (contentDigest == null) input else DigestInputStream(input, contentDigest)
                tmp.outputStream().use { output -> source.copyTo(output, 128 * 1024) }
            } ?: throw IllegalStateException("无法打开文件: $uriString")
            if (!tmp.renameTo(target)) throw IllegalStateException("缓存写入失败")
            return target.absolutePath
        } finally {
            if (tmp.exists()) tmp.delete()
        }
    }

    private fun sampleHashFile(uriString: String): Map<String, Any>? {
        try {
            val descriptor = context.contentResolver.openFileDescriptor(
                Uri.parse(uriString),
                "r",
            ) ?: throw IllegalStateException("无法打开文件: $uriString")
            descriptor.use { parcel ->
                FileInputStream(parcel.fileDescriptor).use { input ->
                    val channel = input.channel
                    val size = channel.size()
                    if (size <= 0) return null
                    val digest = MessageDigest.getInstance("SHA-256")
                    digest.update("comic-reader-sample-v1:$size|".toByteArray(StandardCharsets.UTF_8))
                    val blockBytes = 64 * 1024
                    val lastOffset = (size - blockBytes).coerceAtLeast(0L)
                    val offsets = setOf(
                        0L,
                        (size - blockBytes).coerceAtLeast(0L) / 2,
                        lastOffset,
                    ).sorted()
                    for (offset in offsets) {
                        val length = minOf(blockBytes.toLong(), size - offset).toInt()
                        val buffer = ByteBuffer.allocate(length)
                        channel.position(offset)
                        while (buffer.hasRemaining()) {
                            if (channel.read(buffer) < 0) {
                                throw IllegalStateException("文件在抽样比对期间发生变化")
                            }
                        }
                        digest.update("$offset:$length|".toByteArray(StandardCharsets.UTF_8))
                        digest.update(buffer.array())
                    }
                    val hash = digest.digest().joinToString("") { "%02x".format(it) }
                    return mapOf("hash" to hash, "sampled" to true)
                }
            }
        } catch (_: java.io.IOException) {
            // Some providers expose pipes instead of seekable files.
            return null
        }
    }
}
