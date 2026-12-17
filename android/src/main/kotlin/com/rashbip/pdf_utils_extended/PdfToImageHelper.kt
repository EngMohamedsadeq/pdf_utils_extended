package com.rashbip.pdf_utils_extended

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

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
    private const val MAX_LONG_IMAGE_PIXELS = 30_000_000.0
    private const val MAX_LONG_IMAGE_DIMENSION = 16_384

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

        val createdFiles = mutableListOf<File>()
        val fileDescriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(fileDescriptor)
            var reusableBitmap: Bitmap? = null
            try {
                val pageNumbers = resolvedConfig.pagesIndex ?: (0 until renderer.pageCount).toList()
                if (pageNumbers.any { it < 0 || it >= renderer.pageCount }) {
                    throw IllegalArgumentException("pageNumbers is invalid")
                }

                val pdfImagesPath = ArrayList<String>(pageNumbers.size)
                for (pageIndex in pageNumbers) {
                    val page = renderer.openPage(pageIndex)
                    val bitmap: Bitmap
                    try {
                        val width = (page.width * safeScale).roundToInt().coerceAtLeast(1)
                        val height = (page.height * safeScale).roundToInt().coerceAtLeast(1)
                        bitmap = obtainOrCreatePageBitmap(reusableBitmap, width, height)
                        reusableBitmap = bitmap
                        renderPageIntoBitmap(page, bitmap)
                    } finally {
                        page.close()
                    }

                    val imageName =
                        "split_page_${System.currentTimeMillis()}_${pageIndex + 1}.${resolvedConfig.imgFormat.extension}"
                    val outputFile = File(outDir, imageName)
                    BufferedOutputStream(FileOutputStream(outputFile)).use { out ->
                        if (!bitmap.compress(format, targetQuality, out)) {
                            throw IllegalStateException("Failed to write page image: ${outputFile.absolutePath}")
                        }
                    }
                    createdFiles.add(outputFile)
                    pdfImagesPath.add(outputFile.absolutePath)
                }
                return pdfImagesPath
            } catch (e: Exception) {
                createdFiles.forEach { if (it.exists()) it.delete() }
                throw e
            } finally {
                if (reusableBitmap != null && !reusableBitmap.isRecycled) {
                    reusableBitmap.recycle()
                }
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
        val requestedScale = resolvedConfig.scale.coerceAtLeast(0.05f)
        val format = when (resolvedConfig.imgFormat) {
            ImageFormat.PNG -> Bitmap.CompressFormat.PNG
            ImageFormat.JPG -> Bitmap.CompressFormat.JPEG
        }
        val targetQuality = if (format == Bitmap.CompressFormat.PNG) 100 else resolvedConfig.quality.coerceIn(1, 100)

        val outputFile = File(outputPath)
        val fileDescriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(fileDescriptor)
            try {
                val pageNumbers = resolvedConfig.pagesIndex ?: (0 until renderer.pageCount).toList()
                if (pageNumbers.isEmpty() || pageNumbers.any { it < 0 || it >= renderer.pageCount }) {
                    throw IllegalArgumentException("pageNumbers is invalid")
                }

                val rawSizes = ArrayList<PageDimension>(pageNumbers.size)
                var rawMaxWidth = 0
                var rawTotalHeight = 0L
                for (pageIndex in pageNumbers) {
                    val page = renderer.openPage(pageIndex)
                    try {
                        rawSizes.add(PageDimension(page.width, page.height))
                        if (page.width > rawMaxWidth) rawMaxWidth = page.width
                        rawTotalHeight += page.height
                    } finally {
                        page.close()
                    }
                }

                if (rawMaxWidth <= 0 || rawTotalHeight <= 0L) {
                    throw IllegalArgumentException("Resulting image size is invalid")
                }

                // Cap scale against max dimensions, pixel budget, and available JVM heap (RGB_565 = 2 bytes/px).
                var effectiveScale = requestedScale.toDouble()
                if (rawMaxWidth * effectiveScale > MAX_LONG_IMAGE_DIMENSION) {
                    effectiveScale = min(effectiveScale, MAX_LONG_IMAGE_DIMENSION.toDouble() / rawMaxWidth)
                }
                if (rawTotalHeight * effectiveScale > MAX_LONG_IMAGE_DIMENSION) {
                    effectiveScale = min(effectiveScale, MAX_LONG_IMAGE_DIMENSION.toDouble() / rawTotalHeight)
                }
                val heapPixelBudget = (Runtime.getRuntime().maxMemory() / 4.0) / 2.0
                val pixelBudget = min(MAX_LONG_IMAGE_PIXELS, heapPixelBudget.coerceAtLeast(4_000_000.0))
                val estimatedPixels = (rawMaxWidth * effectiveScale) * (rawTotalHeight * effectiveScale)
                if (estimatedPixels > pixelBudget) {
                    effectiveScale *= sqrt(pixelBudget / estimatedPixels)
                }
                effectiveScale = effectiveScale.coerceAtLeast(0.05)

                val pageSizes = ArrayList<PageDimension>(rawSizes.size)
                var maxWidth = 0
                var totalHeightLong = 0L
                for (raw in rawSizes) {
                    val w = (raw.width * effectiveScale).roundToInt().coerceAtLeast(1)
                    val h = (raw.height * effectiveScale).roundToInt().coerceAtLeast(1)
                    pageSizes.add(PageDimension(w, h))
                    if (w > maxWidth) maxWidth = w
                    totalHeightLong += h
                }

                if (maxWidth <= 0 || totalHeightLong <= 0L || totalHeightLong > Int.MAX_VALUE) {
                    throw IllegalArgumentException("Resulting image size is invalid or too large")
                }
                val totalHeight = totalHeightLong.toInt()

                // RGB_565 uses half the RAM of ARGB_8888 and is lossless for opaque white-background pages.
                val mergedImage = Bitmap.createBitmap(maxWidth, totalHeight, Bitmap.Config.RGB_565)
                var reusablePageBitmap: Bitmap? = null
                try {
                    val mergedCanvas = Canvas(mergedImage)
                    mergedCanvas.drawColor(Color.WHITE)

                    var currentY = 0
                    for ((index, pageIndex) in pageNumbers.withIndex()) {
                        val (width, height) = pageSizes[index]
                        val page = renderer.openPage(pageIndex)
                        val pageBitmap: Bitmap
                        try {
                            pageBitmap = obtainOrCreatePageBitmap(reusablePageBitmap, width, height)
                            reusablePageBitmap = pageBitmap
                            renderPageIntoBitmap(page, pageBitmap)
                        } finally {
                            page.close()
                        }
                        mergedCanvas.drawBitmap(pageBitmap, 0f, currentY.toFloat(), null)
                        currentY += height
                    }

                    outputFile.parentFile?.let { parent ->
                        if (!parent.exists()) {
                            parent.mkdirs()
                        }
                    }
                    BufferedOutputStream(FileOutputStream(outputFile)).use { out ->
                        if (!mergedImage.compress(format, targetQuality, out)) {
                            throw IllegalStateException("Failed to write merged image")
                        }
                    }
                    return outputFile.absolutePath
                } catch (e: Exception) {
                    if (outputFile.exists()) outputFile.delete()
                    throw e
                } finally {
                    if (reusablePageBitmap != null && !reusablePageBitmap.isRecycled) {
                        reusablePageBitmap.recycle()
                    }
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

    private fun obtainOrCreatePageBitmap(existing: Bitmap?, width: Int, height: Int): Bitmap {
        if (existing != null && !existing.isRecycled && existing.width == width && existing.height == height) {
            return existing
        }
        if (existing != null && !existing.isRecycled) {
            existing.recycle()
        }
        return Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    }

    private fun renderPageIntoBitmap(page: PdfRenderer.Page, bitmap: Bitmap) {
        bitmap.eraseColor(Color.WHITE)
        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
    }
}
