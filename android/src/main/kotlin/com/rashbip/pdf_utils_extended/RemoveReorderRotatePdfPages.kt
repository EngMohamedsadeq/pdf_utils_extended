package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

suspend fun getPDFPageRotatorDeleterReorder(
    path: String,
    reorder: List<Int>,
    delete: List<Int>,
    rotate: List<PageRotationInfo>,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("manipulated_", context)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
                val total = doc.numberOfPages
                val deleteSet = delete.toSet()
                val rotateMap = rotate.associate { it.pageNumber to it.rotationAngle }
                val sequence = if (reorder.isNotEmpty()) reorder else (1..total).toList()

                PDDocument().use { newDoc ->
                    sequence.forEach { originalIdx ->
                        if (originalIdx in 1..total && !deleteSet.contains(originalIdx)) {
                            val importedPage = newDoc.importPage(doc.getPage(originalIdx - 1))
                            val degrees = rotateMap[originalIdx] ?: 0
                            if (degrees != 0) {
                                val normalized = ((importedPage.rotation + degrees) % 360 + 360) % 360
                                importedPage.rotation = normalized
                            }
                        }
                    }

                    if (newDoc.numberOfPages == 0) {
                        if (out.exists()) out.delete()
                        return@withContext null
                    }

                    newDoc.save(out)
                }
            }
            out.absolutePath
        } catch (e: Exception) {
            if (out.exists()) {
                out.delete()
            }
            throw e
        }
    }
}
