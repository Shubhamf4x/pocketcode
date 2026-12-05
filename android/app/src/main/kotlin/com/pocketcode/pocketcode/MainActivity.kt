package com.pocketcode.pocketcode

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    private data class Export(val bytes: ByteArray, val reply: MethodChannel.Result)
    private var pending: Export? = null
    private val createDocument = 9301

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocketcode/documents")
            .setMethodCallHandler { call, reply ->
                if (call.method == "readPdfPages") {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        reply.error("pdf", "Missing PDF path", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val pages = PdfAttachment.read(java.io.File(path), java.io.File(filesDir, "attachments"))
                            runOnUiThread { reply.success(pages) }
                        } catch (e: Exception) {
                            runOnUiThread { reply.error("pdf", e.localizedMessage, null) }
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
                    reply.error("picker", e.localizedMessage, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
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
                runOnUiThread { export.reply.error("write", e.localizedMessage, null) }
            }
        }.start()
    }
}
