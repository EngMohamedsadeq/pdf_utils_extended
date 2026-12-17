package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

suspend fun getPDFPagesSize(
    path: String,
    context: Context
): List<List<Double>> {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
            (0 until doc.numberOfPages).map { idx ->
                val page = doc.getPage(idx)
                val box = page.cropBox ?: page.mediaBox
                val rotation = ((page.rotation % 360) + 360) % 360
                val isRotated = rotation == 90 || rotation == 270
                val width = if (isRotated) box.height else box.width
                val height = if (isRotated) box.width else box.height
                listOf((idx + 1).toDouble(), width.toDouble(), height.toDouble())
            }
        }
    }
}
