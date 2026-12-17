package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.multipdf.Splitter
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

suspend fun getSplitPDFPathsByPageCount(
    path: String,
    count: Int,
    context: Context
): List<String>? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val safeCount = count.coerceAtLeast(1)

        PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
            val splitter = Splitter()
            splitter.setSplitAtPage(safeCount)
            val segments = splitter.split(doc)
            val createdFiles = mutableListOf<File>()
            try {
                segments.map { segment ->
                    val out = createTempPdfFile("split_", context)
                    createdFiles.add(out)
                    segment.save(out)
                    out.absolutePath
                }
            } catch (e: Exception) {
                createdFiles.forEach { if (it.exists()) it.delete() }
                throw e
            } finally {
                segments.forEach { segment ->
                    runCatching { segment.close() }
                }
            }
        }
    }
}

suspend fun getSplitPDFPathsByPageNumbers(
    path: String,
    indices: List<Int>,
    context: Context
): List<String>? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)

        PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
            val total = doc.numberOfPages
            if (total == 0) {
                return@withContext emptyList()
            }

            val results = mutableListOf<String>()
            val createdFiles = mutableListOf<File>()
            val sortedIndices = indices.filter { it in 1..total }.distinct().sorted()

            try {
                var last = 1
                for (idx in sortedIndices) {
                    if (idx > last) {
                        val file = savePages(doc, last, idx - 1, context)
                        createdFiles.add(file)
                        results.add(file.absolutePath)
                    }
                    last = idx
                }
                if (last <= total) {
                    val file = savePages(doc, last, total, context)
                    createdFiles.add(file)
                    results.add(file.absolutePath)
                }
                results
            } catch (e: Exception) {
                createdFiles.forEach { if (it.exists()) it.delete() }
                throw e
            }
        }
    }
}

private fun savePages(source: PDDocument, start: Int, end: Int, context: Context): File {
    val out = createTempPdfFile("segment_", context)
    try {
        PDDocument().use { doc ->
            for (i in start..end) {
                doc.importPage(source.getPage(i - 1))
            }
            doc.save(out)
        }
        return out
    } catch (e: Exception) {
        if (out.exists()) {
            out.delete()
        }
        throw e
    }
}
