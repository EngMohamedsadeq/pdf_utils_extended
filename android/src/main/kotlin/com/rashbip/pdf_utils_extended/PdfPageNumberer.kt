package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.util.Matrix
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

enum class TextPlacement {
    TOP_LEFT, TOP_CENTER, TOP_RIGHT,
    BOTTOM_LEFT, BOTTOM_CENTER, BOTTOM_RIGHT
}

suspend fun addPageNumbersToPdf(
    path: String,
    customText: String?, // If null, use "Page n of m"
    imagePath: String?,
    fontSize: Float,
    placement: TextPlacement,
    pagesIndex: List<Int>?,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("numbered_", context)
        val safeFontSize = fontSize.coerceAtLeast(1f)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
                val totalPages = doc.numberOfPages
                val font = PDType1Font.HELVETICA
                val targetSet = pagesIndex?.toSet()

                // Embed optional logo once for the entire document instead of per page.
                val imageFile = imagePath?.takeIf { it.isNotBlank() }?.let { File(it) }?.takeIf { it.exists() && it.isFile }
                val shouldEmbedImage = imageFile != null && (customText?.contains("{image}") == true)
                val pdImage = if (shouldEmbedImage && imageFile != null) {
                    createImageXObjectFromFile(doc, imageFile)
                } else {
                    null
                }
                val scaledImageWidth = if (pdImage != null && pdImage.height > 0) {
                    pdImage.width.toFloat() * (safeFontSize / pdImage.height.toFloat())
                } else {
                    0f
                }

                for (i in 0 until totalPages) {
                    val pageNumber = i + 1
                    if (targetSet == null || targetSet.contains(pageNumber)) {
                        val page = doc.getPage(i)
                        val box = page.cropBox ?: page.mediaBox
                        val originX = box.lowerLeftX
                        val originY = box.lowerLeftY
                        val width = box.width
                        val height = box.height

                        val rawText = customText ?: "Page $pageNumber of $totalPages"
                        val processedText = rawText
                            .replace("\r", " ")
                            .replace("\n", " ")
                            .replace("{n}", pageNumber.toString())
                            .replace("{total}", totalPages.toString())

                        val (prefix, suffix) = if (processedText.contains("{image}")) {
                            val split = processedText.split("{image}", limit = 2)
                            (split.getOrNull(0) ?: "") to (split.getOrNull(1) ?: "")
                        } else {
                            processedText to ""
                        }

                        val prefixWidth = if (prefix.isNotEmpty()) {
                            runCatching { font.getStringWidth(prefix) / 1000f * safeFontSize }.getOrDefault(0f)
                        } else {
                            0f
                        }
                        val suffixWidth = if (suffix.isNotEmpty()) {
                            runCatching { font.getStringWidth(suffix) / 1000f * safeFontSize }.getOrDefault(0f)
                        } else {
                            0f
                        }

                        val totalWidth = prefixWidth + scaledImageWidth + suffixWidth

                        val margin = 30f
                        val (relX, relY) = when (placement) {
                            TextPlacement.TOP_LEFT -> margin to (height - margin - safeFontSize)
                            TextPlacement.TOP_CENTER -> (width - totalWidth) / 2f to (height - margin - safeFontSize)
                            TextPlacement.TOP_RIGHT -> (width - totalWidth - margin) to (height - margin - safeFontSize)
                            TextPlacement.BOTTOM_LEFT -> margin to margin
                            TextPlacement.BOTTOM_CENTER -> (width - totalWidth) / 2f to margin
                            TextPlacement.BOTTOM_RIGHT -> (width - totalWidth - margin) to margin
                        }
                        val baseX = originX + relX
                        val baseY = originY + relY

                        PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                            if (prefix.isNotEmpty()) {
                                cs.beginText()
                                cs.setFont(font, safeFontSize)
                                cs.setTextMatrix(Matrix.getTranslateInstance(baseX, baseY))
                                cs.showText(prefix)
                                cs.endText()
                            }

                            if (pdImage != null && scaledImageWidth > 0f) {
                                cs.drawImage(pdImage, baseX + prefixWidth, baseY, scaledImageWidth, safeFontSize)
                            }

                            if (suffix.isNotEmpty()) {
                                cs.beginText()
                                cs.setFont(font, safeFontSize)
                                cs.setTextMatrix(Matrix.getTranslateInstance(baseX + prefixWidth + scaledImageWidth, baseY))
                                cs.showText(suffix)
                                cs.endText()
                            }
                        }
                    }
                }

                doc.save(out)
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
