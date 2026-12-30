package com.pocketcode.pocketcode

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
    private val imports = ArrayDeque<android.net.Uri>()
    private var picker: MethodChannel.Result? = null
    private var remaining = 0
    private var budget = 0
    private fun readNext(reply: MethodChannel.Result) {
        val uri = imports.removeFirstOrNull() ?: return reply.success(null)
        Thread {
            try {
                require(uri.scheme == "content")
                val name = contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                }?.take(200) ?: "attachment"
                val limit = minOf(20 * 1024 * 1024, budget)
                val bytes = java.io.ByteArrayOutputStream()
                contentResolver.openInputStream(uri)!!.use { input ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        require(count > 0 && bytes.size() + count <= limit)
                        bytes.write(buffer, 0, count)
                    }
                }
                require(bytes.size() > 0)
                val result = mapOf("name" to name, "data" to bytes.toByteArray(), "mime" to contentResolver.getType(uri))
                runOnUiThread {
                    budget -= bytes.size()
                    reply.success(result)
                }
            } catch (_: Exception) {
                runOnUiThread { imports.clear(); reply.error("import", "Check file size or access.", null) }
            }
        }.start()
    }

    private data class Export(val bytes: ByteArray, val reply: MethodChannel.Result)
    private var pending: Export? = null
    private val createDocument = 9301

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Thread {
            runCatching {
                val cutoff = System.currentTimeMillis() - 172800000L
                val legacy = Regex("[a-f0-9]{8}-[a-f0-9]{4}-3[a-f0-9]{3}-[a-f0-9]{4}-[a-f0-9]{12}")
                cacheDir.listFiles()?.forEach { entry ->
                    if (entry.canonicalFile.parentFile == cacheDir.canonicalFile) {
                        if (entry.name.startsWith("pcdoc") && entry.name.endsWith(".tmp") && entry.isFile && entry.lastModified() < cutoff) entry.delete()
                        if (entry.name.matches(legacy) && entry.isDirectory) {
                            entry.listFiles()?.filter { it.isFile && it.canonicalFile.parentFile == entry.canonicalFile && it.lastModified() < cutoff }?.forEach { it.delete() }
                            entry.delete()
                        }
                    }
                }
            }
        }.start()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocketcode/documents")
            .setMethodCallHandler { call, reply ->
                if (call.method == "offline") return@setMethodCallHandler reply.success(
                    android.os.Build.VERSION.SDK_INT >= 31 && android.speech.SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
                )
                if (call.method == "pick") {
                    if (picker != null) return@setMethodCallHandler reply.error("busy", "Picker busy", null)
                    imports.clear()
                    picker = reply
                    remaining = (call.argument<Int>("limit") ?: 1).coerceIn(1,20)
                    budget = 32 * 1024 * 1024
                    try {
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = if (call.argument<Boolean>("photos") == true) "image/*" else "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, remaining > 1)
                        }, 9302)
                    } catch (_: Exception) {
                        picker = null
                        reply.error("picker", "No picker available", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "next") return@setMethodCallHandler readNext(reply)
                if (call.method == "readPdfPages") {
                    val path = call.argument<ByteArray>("bytes")
                    if (path == null || path.size > 20 * 1024 * 1024) {
                        reply.error("pdf", "Missing PDF path", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val file = java.io.File.createTempFile("pcdoc", ".tmp", cacheDir)
                            val pages = try {
                                file.writeBytes(path)
                                PdfAttachment.read(file, cacheDir)
                            } finally { file.delete() }
                            runOnUiThread { reply.success(pages) }
                        } catch (e: Exception) {
                            runOnUiThread { reply.error("pdf", "Document operation failed", null) }
                        }
                    }.start()
                    return@setMethodCallHandler
                }
                if (call.method != "save") {
                    reply.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name.isNullOrBlank() || bytes == null) {
                    reply.error("invalid", "Missing file name or content", null)
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    reply.error("busy", "Finish the open save dialog first", null)
                    return@setMethodCallHandler
                }
                val mime = when (name.substringAfterLast('.')) {
                    "pdf" -> "application/pdf"
                    "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                    "csv" -> "text/csv"
                    "json" -> "application/json"
                    "md" -> "text/markdown"
                    else -> "text/plain"
                }
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mime
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                pending = Export(bytes, reply)
                try {
                    startActivityForResult(intent, createDocument)
                } catch (e: Exception) {
                    pending = null
                    reply.error("picker", "Document operation failed", null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 9302) {
            val reply = picker ?: return
            picker = null
            if (resultCode == Activity.RESULT_OK) {
                val clip = data?.clipData
                if (clip != null) {
                    if (clip.itemCount > remaining) return reply.error("limit", "Too many files", null)
                    for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { imports.add(it) }
                } else data?.data?.let { imports.add(it) }
            }
            reply.success(imports.size)
            return
        }
        if (requestCode != createDocument) return
        val export = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            export.reply.success(false)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(uri, "wt") ?: throw IOException("Could not open the selected file")
                stream.use { it.write(export.bytes) }
                runOnUiThread { export.reply.success(true) }
            } catch (e: Exception) {
                runOnUiThread { export.reply.error("write", "Document operation failed", null) }
            }
        }.start()
    }
}
