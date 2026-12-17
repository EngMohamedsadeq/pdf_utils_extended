package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

suspend fun getPdfEncrypted(
    path: String,
    owner: String,
    user: String,
    allowPrinting: Boolean,
    allowModifyContents: Boolean,
    allowCopy: Boolean,
    context: Context,
    allowModifyAnnotations: Boolean = true,
    allowFillIn: Boolean = true,
    allowScreenReaders: Boolean = true,
    allowAssembly: Boolean = true,
    allowDegradedPrinting: Boolean = true,
    useAes128: Boolean = true,
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = requireExistingFile(path)
        val out = createTempPdfFile("encrypted_", context)

        try {
            PDDocument.load(sourceFile, createPdfMemoryUsageSetting(context)).use { doc ->
                val ap = AccessPermission().apply {
                    setCanPrint(allowPrinting)
                    setCanModify(allowModifyContents)
                    setCanExtractContent(allowCopy)
                    setCanModifyAnnotations(allowModifyAnnotations)
                    setCanFillInForm(allowFillIn)
                    setCanExtractForAccessibility(allowScreenReaders)
                    setCanAssembleDocument(allowAssembly)
                    setCanPrintDegraded(allowDegradedPrinting)
                }

                val policy = StandardProtectionPolicy(owner, user, ap).apply {
                    encryptionKeyLength = 128
                    isPreferAES = useAes128
                }
                doc.protect(policy)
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
