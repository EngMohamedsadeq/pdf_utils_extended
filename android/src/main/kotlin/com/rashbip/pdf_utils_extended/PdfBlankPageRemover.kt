package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.contentstream.operator.Operator
import com.tom_roush.pdfbox.pdfparser.PDFStreamParser
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.text.PDFTextStripper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val VISIBLE_PAINT_OPERATORS = setOf(
    "S", "s", "f", "F", "f*", "B", "B*", "b", "b*", "sh", "BI"
)

suspend fun removeBlankPagesFromPdf(
    path: String,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("cleaned_", context)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { sourceDoc ->
                PDDocument().use { resultDoc ->
                    val stripper = PDFTextStripper()
                    val totalPages = sourceDoc.numberOfPages

                    for (i in 0 until totalPages) {
                        val page = sourceDoc.getPage(i)

                        // 1. Check for text
                        stripper.startPage = i + 1
                        stripper.endPage = i + 1
                        val hasText = stripper.getText(sourceDoc).isNotBlank()

                        // 2. Check for images/forms, annotations, or vector drawings
                        val hasContent = hasText ||
                            hasXObjectGraphics(page) ||
                            hasAnnotations(page) ||
                            hasVectorDrawings(page)

                        if (hasContent) {
                            // importPage already adds the page to resultDoc.
                            resultDoc.importPage(page)
                        }
                    }

                    if (resultDoc.numberOfPages == 0) {
                        if (out.exists()) out.delete()
                        return@withContext null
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

private fun hasXObjectGraphics(page: PDPage): Boolean {
    val resources = page.resources ?: return false
    val xObjectNames = resources.xObjectNames ?: return false
    for (name in xObjectNames) {
        val xObject = runCatching { resources.getXObject(name) }.getOrNull() ?: continue
        if (xObject is PDImageXObject || xObject is PDFormXObject) {
            return true
        }
    }
    return false
}

private fun hasAnnotations(page: PDPage): Boolean {
    return runCatching { page.annotations.isNotEmpty() }.getOrDefault(false)
}

private fun hasVectorDrawings(page: PDPage): Boolean {
    return try {
        val parser = PDFStreamParser(page)
        parser.parse()
        parser.tokens.any { token ->
            token is Operator && token.name in VISIBLE_PAINT_OPERATORS
        }
    } catch (_: Exception) {
        false
    }
}
