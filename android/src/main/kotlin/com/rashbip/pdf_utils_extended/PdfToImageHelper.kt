package com.rashbip.pdf_utils_extended

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import kotlin.math.roundToInt

enum class ImageFormat(val extension: String) {
    PNG("png"),
    JPG("jpg")
}

class PdfToImagesConfig {
    var pagesIndex: List<Int>? = null
    var imgFormat: ImageFormat = ImageFormat.PNG
    var quality: Int = 100
    var scale: Float = 3.0f

    constructor(configMap: Map<String, Any?>?) {
        configMap ?: return

        val rawPagesIndex = configMap["pagesIndex"]
        pagesIndex =
            (rawPagesIndex as? List<*>)?.takeIf { items -> items.all { it is Number } }?.map {
                (it as Number).toInt()
            }

        val rawImgFormat = configMap["imgFormat"]
        imgFormat =
            when (rawImgFormat) {
                is ImageFormat -> rawImgFormat
                is String ->
                    runCatching { ImageFormat.valueOf(rawImgFormat.uppercase()) }
                        .getOrDefault(imgFormat)
                else -> imgFormat
            }

        val rawQuality = configMap["quality"]
        quality = ((rawQuality as? Number)?.toInt() ?: quality).coerceIn(1, 100)

        val rawScale = configMap["scale"]
        scale = ((rawScale as? Number)?.toFloat() ?: scale).coerceAtLeast(0.05f)
    }

    constructor()
}

private data class PageDimension(val width: Int, val height: Int)

object PdfToImageHelper {
    fun pdfToImages(
        inputPath: String,
        outputDirectory: String,
        config: PdfToImagesConfig?
    ): List<String> {
        val file = File(inputPath)
        if (inputPath.isBlank() || !file.exists() || !file.isFile) {
            throw FileNotFoundException("File does not exist: $inputPath")
        }

        val resolvedConfig = config ?: PdfToImagesConfig()
        val safeScale = resolvedConfig.scale.coerceAtLeast(0.05f)
        val format = when (resolvedConfig.imgFormat) {
            ImageFormat.PNG -> Bitmap.CompressFormat.PNG
            ImageFormat.JPG -> Bitmap.CompressFormat.JPEG
        }
        val targetQuality = if (format == Bitmap.CompressFormat.PNG) 100 else resolvedConfig.quality.coerceIn(1, 100)

        val outDir = File(outputDirectory)
        if (!outDir.exists() && !outDir.mkdirs()) {
            throw IllegalStateException("Failed to create output directory: $outputDirectory")
        }

        val fileDescriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(fileDescriptor)
            try {
                val pageNumbers = resolvedConfig.pagesIndex ?: (0 until renderer.pageCount).toList()
                if (pageNumbers.any { it < 0 || it >= renderer.pageCount }) {
                    throw IllegalArgumentException("pageNumbers is invalid")
                }

                val pdfImagesPath = mutableListOf<String>()
                for (pageIndex in pageNumbers) {
                    val page = renderer.openPage(pageIndex)
                    val bitmap = try {
                        renderPageToBitmap(page, safeScale)
                    } finally {
                        page.close()
                    }

                    try {
                        val imageName =
                            "split_page_${System.currentTimeMillis()}_${pageIndex + 1}.${resolvedConfig.imgFormat.extension}"
                        val outputFile = File(outDir, imageName)
                        FileOutputStream(outputFile).use { out ->
                            if (!bitmap.compress(format, targetQuality, out)) {
                                throw IllegalStateException("Failed to write page image: ${outputFile.absolutePath}")
                            }
                        }
                        pdfImagesPath.add(outputFile.absolutePath)
                    } finally {
                        if (!bitmap.isRecycled) {
                            bitmap.recycle()
                        }
                    }
                }
                return pdfImagesPath
            } finally {
                renderer.close()
            }
        } finally {
            fileDescriptor.close()
        }
    }

    fun pdfToLongImage(inputPath: String, outputPath: String, config: PdfToImagesConfig?): String {
        val file = File(inputPath)
        if (inputPath.isBlank() || !file.exists() || !file.isFile) {
            throw FileNotFoundException("File does not exist: $inputPath")
        }

        val resolvedConfig = config ?: PdfToImagesConfig()
        val safeScale = resolvedConfig.scale.coerceAtLeast(0.05f)
        val format = when (resolvedConfig.imgFormat) {
            ImageFormat.PNG -> Bitmap.CompressFormat.PNG
            ImageFormat.JPG -> Bitmap.CompressFormat.JPEG
        }
        val targetQuality = if (format == Bitmap.CompressFormat.PNG) 100 else resolvedConfig.quality.coerceIn(1, 100)

        val fileDescriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(fileDescriptor)
            try {
                val pageNumbers = resolvedConfig.pagesIndex ?: (0 until renderer.pageCount).toList()
                if (pageNumbers.isEmpty() || pageNumbers.any { it < 0 || it >= renderer.pageCount }) {
                    throw IllegalArgumentException("pageNumbers is invalid")
                }

                val pageSizes = mutableListOf<PageDimension>()
                for (pageIndex in pageNumbers) {
                    val page = renderer.openPage(pageIndex)
                    try {
                        val width = (page.width * safeScale).roundToInt().coerceAtLeast(1)
                        val height = (page.height * safeScale).roundToInt().coerceAtLeast(1)
                        pageSizes.add(PageDimension(width, height))
                    } finally {
                        page.close()
                    }
                }

                val totalHeightLong = pageSizes.fold(0L) { acc, size -> acc + size.height }
                val maxWidth = pageSizes.maxOfOrNull { it.width } ?: 0
                if (maxWidth <= 0 || totalHeightLong <= 0 || totalHeightLong > Int.MAX_VALUE) {
                    throw IllegalArgumentException("Resulting image size is invalid or too large")
                }
                val totalHeight = totalHeightLong.toInt()

                val mergedImage = Bitmap.createBitmap(maxWidth, totalHeight, Bitmap.Config.ARGB_8888)
                try {
                    val mergedCanvas = Canvas(mergedImage)
                    mergedCanvas.drawColor(Color.WHITE)

                    var currentY = 0
                    for ((index, pageIndex) in pageNumbers.withIndex()) {
                        val page = renderer.openPage(pageIndex)
                        val (width, height) = pageSizes[index]
                        val pageBitmap = try {
                            renderPageToBitmap(page, width, height)
                        } finally {
                            page.close()
                        }
                        try {
                            mergedCanvas.drawBitmap(pageBitmap, 0f, currentY.toFloat(), null)
                            currentY += height
                        } finally {
                            if (!pageBitmap.isRecycled) {
                                pageBitmap.recycle()
                            }
                        }
                    }

                    val outputFile = File(outputPath)
                    outputFile.parentFile?.let { parent ->
                        if (!parent.exists()) {
                            parent.mkdirs()
                        }
                    }
                    FileOutputStream(outputFile).use { out ->
                        if (!mergedImage.compress(format, targetQuality, out)) {
                            throw IllegalStateException("Failed to write merged image")
                        }
                    }
                    return outputFile.absolutePath
                } finally {
                    if (!mergedImage.isRecycled) {
                        mergedImage.recycle()
                    }
                }
            } finally {
                renderer.close()
            }
        } finally {
            fileDescriptor.close()
        }
    }

    private fun renderPageToBitmap(page: PdfRenderer.Page, scale: Float): Bitmap {
        val width = (page.width * scale).roundToInt().coerceAtLeast(1)
        val height = (page.height * scale).roundToInt().coerceAtLeast(1)
        return renderPageToBitmap(page, width, height)
    }

    private fun renderPageToBitmap(page: PdfRenderer.Page, width: Int, height: Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(Color.WHITE)
        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
        return bitmap
    }
}
