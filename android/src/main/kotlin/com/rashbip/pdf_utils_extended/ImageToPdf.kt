package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

suspend fun getPdfsFromImages(
    images: List<String>,
    single: Boolean,
    context: Context
): List<String> {
    return withContext(Dispatchers.IO) {
        if (images.isEmpty()) {
            return@withContext emptyList()
        }

        val imageFiles = images.map { requireExistingFile(it) }

        if (single) {
            val out = createTempPdfFile("converted_", context)
            try {
                PDDocument().use { doc ->
                    for (imageFile in imageFiles) {
                        val pdImage = createImageXObjectFromFile(doc, imageFile)
                        val page = PDPage(PDRectangle(pdImage.width.toFloat(), pdImage.height.toFloat()))
                        doc.addPage(page)
                        PDPageContentStream(doc, page).use { cs ->
                            cs.drawImage(pdImage, 0f, 0f)
                        }
                    }
                    doc.save(out)
                }
                listOf(out.absolutePath)
            } catch (e: Exception) {
                if (out.exists()) {
                    out.delete()
                }
                throw e
            }
        } else {
            val createdFiles = mutableListOf<File>()
            try {
                imageFiles.map { imageFile ->
                    val out = createTempPdfFile("converted_", context)
                    createdFiles.add(out)
                    PDDocument().use { doc ->
                        val pdImage = createImageXObjectFromFile(doc, imageFile)
                        val page = PDPage(PDRectangle(pdImage.width.toFloat(), pdImage.height.toFloat()))
                        doc.addPage(page)
                        PDPageContentStream(doc, page).use { cs ->
                            cs.drawImage(pdImage, 0f, 0f)
                        }
                        doc.save(out)
                    }
                    out.absolutePath
                }
            } catch (e: Exception) {
                createdFiles.forEach { if (it.exists()) it.delete() }
                throw e
            }
        }
    }
}
