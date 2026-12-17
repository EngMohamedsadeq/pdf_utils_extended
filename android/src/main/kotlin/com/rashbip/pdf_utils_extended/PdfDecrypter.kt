package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

suspend fun getPdfDecrypted(
    path: String,
    password: String,
    context: Context
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("decrypted_", context)

        try {
            PDDocument.load(sourceFile, password, createPdfMemoryUsageSetting(context)).use { doc ->
                doc.isAllSecurityToBeRemoved = true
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
