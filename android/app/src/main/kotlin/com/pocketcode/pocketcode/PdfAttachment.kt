package com.pocketcode.pocketcode

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Build
import androidx.core.graphics.createBitmap
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

internal object PdfAttachment {
    fun read(file: File, ownedDirectory: File): Any {
        require(file.canonicalFile.parentFile == ownedDirectory.canonicalFile) { "Reattach the PDF from this device." }
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            check(file.delete())
            PdfRenderer(descriptor).use { pdf ->
                if (Build.VERSION.SDK_INT >= 35) {
                    val text = StringBuilder()
                    var allText = true
                    for (index in 0 until pdf.pageCount) {
                        val pageText = pdf.openPage(index).use { page -> page.textContents.joinToString("\n") { it.text } }
                        if (pageText.isBlank()) {
                            allText = false
                            break
                        }
                        val remaining = 120000 - text.length
                        if (pageText.length + 1 > remaining) {
                            return text.append(pageText.take(remaining)).append("\n[PDF text truncated at 120000 characters]").toString()
                        }
                        text.appendLine(pageText)
                    }
                    if (allText && text.isNotEmpty()) return text.toString()
                }
                require(pdf.pageCount in 1..30) { "Split this scanned PDF into sections of at most 30 pages." }
                val pages = mutableListOf<ByteArray>()
                var total = 0
                for (index in 0 until pdf.pageCount) {
                    pdf.openPage(index).use { page ->
                        val scale = 1200.0 / max(page.width, page.height)
                        val bitmap = createBitmap(max(1,(page.width * scale).roundToInt()),
                            max(1,(page.height * scale).roundToInt()), Bitmap.Config.ARGB_8888)
                        try {
                            bitmap.eraseColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val output = ByteArrayOutputStream()
                            check(bitmap.compress(Bitmap.CompressFormat.JPEG, 70, output))
                            total += output.size()
                            require(total <= 4 * 1024 * 1024) { "Split this image-heavy PDF into smaller sections." }
                            pages.add(output.toByteArray())
                        } finally {
                            bitmap.recycle()
                        }
                    }
                }
                return pages
            }
        }
    }
}
