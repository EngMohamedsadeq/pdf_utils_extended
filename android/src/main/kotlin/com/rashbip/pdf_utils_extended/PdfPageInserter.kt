package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

suspend fun insertPageToPdf(
    sourcePath: String,
    insertPath: String,
    index: Int, // 0-based index where the new page(s) will be inserted
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(sourcePath)
        val insertFile = requireExistingFile(insertPath)
        val memoryUsage = createPdfMemoryUsageSetting(context)
        val out = createTempPdfFile("inserted_", context)

        try {
            PDDocument.load(sourceFile, memoryUsage).use { mainDoc ->
                val temporaryDoc = if (insertPath.lowercase().endsWith(".pdf")) {
                    PDDocument.load(insertFile, memoryUsage)
                } else {
                    PDDocument().also { doc ->
                        val pdImage = createImageXObjectFromFile(doc, insertFile)
                        val page = PDPage(PDRectangle(pdImage.width.toFloat(), pdImage.height.toFloat()))
                        doc.addPage(page)
                        PDPageContentStream(doc, page).use { cs ->
                            cs.drawImage(pdImage, 0f, 0f)
                        }
                    }
                }

                temporaryDoc.use { tempDoc ->
                    val totalPages = mainDoc.numberOfPages
                    val targetIndex = index.coerceIn(0, totalPages)

                    PDDocument().use { finalDoc ->
                        for (i in 0 until totalPages) {
                            if (i == targetIndex) {
                                for (pageToInsert in tempDoc.pages) {
                                    finalDoc.importPage(pageToInsert)
                                }
                            }
                            finalDoc.importPage(mainDoc.getPage(i))
                        }
                        if (targetIndex >= totalPages) {
                            for (pageToInsert in tempDoc.pages) {
                                finalDoc.importPage(pageToInsert)
                            }
                        }

                        finalDoc.save(out)
                    }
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
