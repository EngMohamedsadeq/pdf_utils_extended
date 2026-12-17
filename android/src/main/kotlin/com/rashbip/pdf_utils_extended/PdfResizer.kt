package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.multipdf.LayerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.util.Matrix
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.min

suspend fun resizePdfPages(
    path: String,
    targetWidth: Float,
    targetHeight: Float,
    pagesIndex: List<Int>?,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        if (targetWidth <= 0f || targetHeight <= 0f) {
            throw IllegalArgumentException("Target width and height must be positive")
        }

        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("resized_", context)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { sourceDoc ->
                PDDocument().use { resultDoc ->
                    val layerUtility = LayerUtility(resultDoc)
                    val resizeSet = pagesIndex?.toSet()

                    sourceDoc.pages.forEachIndexed { idx, sourcePage ->
                        val pageNumber = idx + 1
                        if (resizeSet == null || resizeSet.contains(pageNumber)) {
                            val targetPage = PDPage(PDRectangle(targetWidth, targetHeight))
                            resultDoc.addPage(targetPage)

                            val form = layerUtility.importPageAsForm(sourceDoc, sourcePage)
                            val sourceBox = sourcePage.cropBox ?: sourcePage.mediaBox
                            val rotation = ((sourcePage.rotation % 360) + 360) % 360
                            val isRotated = rotation == 90 || rotation == 270
                            val effectiveWidth = if (isRotated) sourceBox.height else sourceBox.width
                            val effectiveHeight = if (isRotated) sourceBox.width else sourceBox.height

                            if (effectiveWidth > 0f && effectiveHeight > 0f) {
                                val scale = min(targetWidth / effectiveWidth, targetHeight / effectiveHeight)
                                val scaledWidth = effectiveWidth * scale
                                val scaledHeight = effectiveHeight * scale
                                val dx = (targetWidth - scaledWidth) / 2f
                                val dy = (targetHeight - scaledHeight) / 2f

                                PDPageContentStream(
                                    resultDoc,
                                    targetPage,
                                    PDPageContentStream.AppendMode.APPEND,
                                    true,
                                    true
                                ).use { cs ->
                                    cs.transform(Matrix.getTranslateInstance(dx, dy))
                                    cs.transform(Matrix.getScaleInstance(scale, scale))
                                    when (rotation) {
                                        90 -> {
                                            cs.transform(Matrix.getTranslateInstance(0f, sourceBox.width))
                                            cs.transform(Matrix.getRotateInstance(Math.toRadians(-90.0), 0f, 0f))
                                        }
                                        180 -> {
                                            cs.transform(Matrix.getTranslateInstance(sourceBox.width, sourceBox.height))
                                            cs.transform(Matrix.getRotateInstance(Math.toRadians(180.0), 0f, 0f))
                                        }
                                        270 -> {
                                            cs.transform(Matrix.getTranslateInstance(sourceBox.height, 0f))
                                            cs.transform(Matrix.getRotateInstance(Math.toRadians(90.0), 0f, 0f))
                                        }
                                    }
                                    if (sourceBox.lowerLeftX != 0f || sourceBox.lowerLeftY != 0f) {
                                        cs.transform(Matrix.getTranslateInstance(-sourceBox.lowerLeftX, -sourceBox.lowerLeftY))
                                    }
                                    cs.drawForm(form)
                                }
                            }
                        } else {
                            // importPage already adds the imported page to resultDoc.
                            resultDoc.importPage(sourcePage)
                        }
                    }

                    resultDoc.save(out)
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
