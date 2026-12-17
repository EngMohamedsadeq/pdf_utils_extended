package com.rashbip.pdf_utils_extended

import android.content.Context
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

suspend fun getPdfValidityAndProtection(
    path: String,
    password: String,
    context: Context
): List<Boolean> {
    return withContext(Dispatchers.IO) {
        val sourceFile = File(path)
        if (path.isBlank() || !sourceFile.exists() || !sourceFile.isFile) {
            return@withContext listOf(false, false, false, false, false)
        }

        val memoryUsage = createPdfMemoryUsageSetting(context)
        try {
            PDDocument.load(sourceFile, password, memoryUsage).use { doc ->
                val isEncrypted = doc.isEncrypted
                val isOpenProtected = if (!isEncrypted) {
                    false
                } else if (password.isEmpty()) {
                    false
                } else {
                    !canOpenWithEmptyPassword(sourceFile, memoryUsage)
                }

                val ap = doc.currentAccessPermission
                listOf(
                    true, // isValid
                    isEncrypted, // isOwnerPasswordProtected
                    isOpenProtected, // isOpenPasswordProtected
                    ap?.canPrint() ?: true, // isPrintingAllowed
                    ap?.canModify() ?: true, // isModifyContentsAllowed
                )
            }
        } catch (_: InvalidPasswordException) {
            // The file is a valid PDF, but requires an open/user password.
            listOf(true, true, true, false, false)
        } catch (_: Exception) {
            listOf(false, false, false, false, false)
        }
    }
}

private fun canOpenWithEmptyPassword(
    sourceFile: File,
    memoryUsage: com.tom_roush.pdfbox.io.MemoryUsageSetting
): Boolean {
    return try {
        PDDocument.load(sourceFile, "", memoryUsage).use { true }
    } catch (_: Exception) {
        false
    }
}
