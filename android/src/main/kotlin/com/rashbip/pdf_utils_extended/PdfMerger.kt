package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

suspend fun getMergedPDFPath(
    paths: List<String>,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFiles = paths.map { requireExistingFile(it) }
        if (sourceFiles.isEmpty()) {
            return@withContext null
        }

        val output = createTempPdfFile("merged_", context)
        try {
            val merger = PDFMergerUtility()
            merger.destinationFileName = output.absolutePath
            sourceFiles.forEach { merger.addSource(it) }
            merger.mergeDocuments(createPdfMemoryUsageSetting(context))
            output.absolutePath
        } catch (e: Exception) {
            if (output.exists()) {
                output.delete()
            }
            throw e
        }
    }
}
