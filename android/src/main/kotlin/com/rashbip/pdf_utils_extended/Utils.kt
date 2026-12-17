package com.rashbip.pdf_utils_extended

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException

private const val DEFAULT_MAX_MAIN_MEMORY_BYTES = 32L * 1024L * 1024L

class Utils {
    fun getURI(path: String): Uri {
        return if (path.startsWith("/")) Uri.fromFile(File(path)) else Uri.parse(path)
    }

    fun deleteTempFiles(files: List<File>) {
        files.forEach { it.delete() }
    }
}

data class PageRotationInfo(val pageNumber: Int, val rotationAngle: Int)

internal fun createPdfMemoryUsageSetting(context: Context): MemoryUsageSetting {
    return MemoryUsageSetting
        .setupMixed(DEFAULT_MAX_MAIN_MEMORY_BYTES)
        .setTempDir(context.cacheDir)
}

internal fun createTempPdfFile(prefix: String, context: Context): File {
    return File.createTempFile(prefix, ".pdf", context.cacheDir)
}

internal fun requireExistingFile(path: String): File {
    val file = File(path)
    if (path.isBlank() || !file.exists() || !file.isFile) {
        throw FileNotFoundException("File does not exist: $path")
    }
    return file
}

internal fun createImageXObjectFromFile(doc: PDDocument, imageFile: File): PDImageXObject {
    val lowerName = imageFile.name.lowercase()
    return if (lowerName.endsWith(".jpg") || lowerName.endsWith(".jpeg")) {
        FileInputStream(imageFile).use { input ->
            JPEGFactory.createFromStream(doc, input)
        }
    } else {
        val bitmap = BitmapFactory.decodeFile(imageFile.absolutePath)
            ?: throw IllegalArgumentException("Unable to decode image: ${imageFile.absolutePath}")
        try {
            LosslessFactory.createFromImage(doc, bitmap)
        } finally {
            if (!bitmap.isRecycled) {
                bitmap.recycle()
            }
        }
    }
}
