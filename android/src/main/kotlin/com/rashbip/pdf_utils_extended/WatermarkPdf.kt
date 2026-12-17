package com.rashbip.pdf_utils_extended

import android.content.Context
import android.graphics.Color
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.graphics.state.PDExtendedGraphicsState
import com.tom_roush.pdfbox.util.Matrix
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

enum class WatermarkPlacement {
    TOP_LEFT, TOP_CENTER, TOP_RIGHT,
    CENTER_LEFT, CENTER, CENTER_RIGHT,
    BOTTOM_LEFT, BOTTOM_CENTER, BOTTOM_RIGHT,
    CUSTOM
}

suspend fun getWatermarkedPDFPath(
    path: String,
    text: String,
    imagePath: String?,
    fontSize: Float,
    colorHex: String,
    backgroundColorHex: String?,
    opacity: Float,
    placement: WatermarkPlacement,
    customX: Float?,
    customY: Float?,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("watermarked_", context)
        val safeFontSize = fontSize.coerceAtLeast(1f)
        val safeOpacity = opacity.coerceIn(0f, 1f)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
                val font = PDType1Font.HELVETICA_BOLD

                val textColor = runCatching { Color.parseColor(colorHex) }.getOrDefault(Color.BLACK)
                val r = Color.red(textColor) / 255f
                val g = Color.green(textColor) / 255f
                val b = Color.blue(textColor) / 255f

                val bgColor = backgroundColorHex?.takeIf { it.isNotBlank() }?.let {
                    runCatching { Color.parseColor(it) }.getOrNull()
                }
                val br = bgColor?.let { Color.red(it) / 255f }
                val bg = bgColor?.let { Color.green(it) / 255f }
                val bb = bgColor?.let { Color.blue(it) / 255f }

                val imageFile = imagePath?.takeIf { it.isNotBlank() }?.let { File(it) }?.takeIf { it.exists() && it.isFile }
                val hasImageToken = text.contains("{image}")
                val shouldDrawImage = imageFile != null && (hasImageToken || text.isBlank())

                // Decode and embed watermark image once for the entire document.
                val pdImage = if (shouldDrawImage && imageFile != null) {
                    createImageXObjectFromFile(doc, imageFile)
                } else {
                    null
                }
                val scaledImageWidth = if (pdImage != null && pdImage.height > 0) {
                    pdImage.width.toFloat() * (safeFontSize / pdImage.height.toFloat())
                } else {
                    0f
                }

                val sanitizedText = text.replace("\r", " ").replace("\n", " ")
                val (prefix, suffix) = if (hasImageToken) {
                    val split = sanitizedText.split("{image}", limit = 2)
                    (split.getOrNull(0) ?: "") to (split.getOrNull(1) ?: "")
                } else {
                    sanitizedText to ""
                }

                val prefixWidth = if (prefix.isNotEmpty()) safeStringWidth(font, prefix, safeFontSize) else 0f
                val suffixWidth = if (suffix.isNotEmpty()) safeStringWidth(font, suffix, safeFontSize) else 0f
                val totalWidth = prefixWidth + scaledImageWidth + suffixWidth

                val graphicsState = PDExtendedGraphicsState().apply {
                    nonStrokingAlphaConstant = safeOpacity
                    strokingAlphaConstant = safeOpacity
                }

                for (page in doc.pages) {
                    val box = page.cropBox ?: page.mediaBox
                    val originX = box.lowerLeftX
                    val originY = box.lowerLeftY
                    val width = box.width
                    val height = box.height

                    val margin = 50f
                    val (relX, relY) = when (placement) {
                        WatermarkPlacement.TOP_LEFT -> margin to (height - margin - safeFontSize)
                        WatermarkPlacement.TOP_CENTER -> (width - totalWidth) / 2f to (height - margin - safeFontSize)
                        WatermarkPlacement.TOP_RIGHT -> (width - totalWidth - margin) to (height - margin - safeFontSize)
                        WatermarkPlacement.CENTER_LEFT -> margin to (height - safeFontSize) / 2f
                        WatermarkPlacement.CENTER -> (width - totalWidth) / 2f to (height - safeFontSize) / 2f
                        WatermarkPlacement.CENTER_RIGHT -> (width - totalWidth - margin) to (height - safeFontSize) / 2f
                        WatermarkPlacement.BOTTOM_LEFT -> margin to margin
                        WatermarkPlacement.BOTTOM_CENTER -> (width - totalWidth) / 2f to margin
                        WatermarkPlacement.BOTTOM_RIGHT -> (width - totalWidth - margin) to margin
                        WatermarkPlacement.CUSTOM -> (customX ?: 0f) to (customY ?: 0f)
                    }
                    val x = originX + relX
                    val y = originY + relY

                    PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                        cs.setGraphicsStateParameters(graphicsState)

                        if (br != null && bg != null && bb != null && totalWidth > 0f) {
                            cs.setNonStrokingColor(br, bg, bb)
                            cs.addRect(x - 5f, y - 5f, totalWidth + 10f, safeFontSize + 10f)
                            cs.fill()
                        }

                        cs.setNonStrokingColor(r, g, b)

                        if (prefix.isNotEmpty()) {
                            cs.beginText()
                            cs.setFont(font, safeFontSize)
                            cs.setTextMatrix(Matrix.getTranslateInstance(x, y))
                            cs.showText(prefix)
                            cs.endText()
                        }

                        if (pdImage != null && scaledImageWidth > 0f) {
                            cs.drawImage(pdImage, x + prefixWidth, y, scaledImageWidth, safeFontSize)
                        }

                        if (suffix.isNotEmpty()) {
                            cs.beginText()
                            cs.setFont(font, safeFontSize)
                            cs.setTextMatrix(Matrix.getTranslateInstance(x + prefixWidth + scaledImageWidth, y))
                            cs.showText(suffix)
                            cs.endText()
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

private fun safeStringWidth(font: PDType1Font, text: String, fontSize: Float): Float {
    return runCatching { font.getStringWidth(text) / 1000f * fontSize }.getOrDefault(0f)
}
