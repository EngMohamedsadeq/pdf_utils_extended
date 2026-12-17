package com.rashbip.pdf_utils_extended

import android.content.Context
import android.graphics.Bitmap
import com.tom_roush.pdfbox.cos.COSDictionary
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.cos.COSStream
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.font.PDSimpleFont
import com.tom_roush.pdfbox.pdmodel.font.PDType0Font
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Collections
import java.util.IdentityHashMap
import kotlin.math.floor
import kotlin.math.roundToInt

private const val MAX_MAIN_MEMORY_BYTES = 32L * 1024L * 1024L
private const val MIN_IMAGE_DIMENSION = 16
private const val MIN_IMAGE_BYTES_WITHOUT_SCALE = 2048L

private val STANDARD_14_FONTS = setOf(
    "Courier",
    "Courier-Bold",
    "Courier-Oblique",
    "Courier-BoldOblique",
    "Helvetica",
    "Helvetica-Bold",
    "Helvetica-Oblique",
    "Helvetica-BoldOblique",
    "Times-Roman",
    "Times-Bold",
    "Times-Italic",
    "Times-BoldItalic",
    "Symbol",
    "ZapfDingbats",
)

private val SUBSET_PREFIX_REGEX = Regex("^[A-Z]{6}\\+.*")

suspend fun getCompressedPDFPath(
    path: String,
    quality: Int,
    scale: Double,
    context: Context,
    unEmbedFonts: Boolean = false,
): String? {
    return withContext(Dispatchers.IO) {
        val sourceFile = File(path)
        if (!sourceFile.exists() || !sourceFile.isFile) {
            return@withContext null
        }

        val safeQuality = quality.coerceIn(1, 100)
        val safeScale = scale.coerceIn(0.1, 1.0)
        val memoryUsageSetting = MemoryUsageSetting
            .setupMixed(MAX_MAIN_MEMORY_BYTES)
            .setTempDir(context.cacheDir)

        val outFile = File.createTempFile("compressed_", ".pdf", context.cacheDir)

        try {
            PDDocument.load(sourceFile, memoryUsageSetting).use { doc ->
                val processedImages = IdentityHashMap<COSStream, PDImageXObject?>()
                val visitedForms = Collections.newSetFromMap(IdentityHashMap<COSStream, Boolean>())
                val visitedResources = Collections.newSetFromMap(IdentityHashMap<COSDictionary, Boolean>())
                val visitedFonts = Collections.newSetFromMap(IdentityHashMap<COSDictionary, Boolean>())

                for (page in doc.pages) {
                    val resources = page.resources ?: continue
                    compressResources(
                        doc = doc,
                        resources = resources,
                        quality = safeQuality,
                        scale = safeScale,
                        unEmbedFonts = unEmbedFonts,
                        processedImages = processedImages,
                        visitedForms = visitedForms,
                        visitedResources = visitedResources,
                        visitedFonts = visitedFonts,
                    )
                }

                doc.save(outFile)
            }

            // Never return a compressed file larger than the original; copy the original instead
            // so the caller always receives an isolated output file without modifying the source.
            if (outFile.length() >= sourceFile.length()) {
                sourceFile.copyTo(outFile, overwrite = true)
            }

            outFile.absolutePath
        } catch (e: Exception) {
            if (outFile.exists()) {
                outFile.delete()
            }
            throw e
        }
    }
}

private fun compressResources(
    doc: PDDocument,
    resources: PDResources,
    quality: Int,
    scale: Double,
    unEmbedFonts: Boolean,
    processedImages: IdentityHashMap<COSStream, PDImageXObject?>,
    visitedForms: MutableSet<COSStream>,
    visitedResources: MutableSet<COSDictionary>,
    visitedFonts: MutableSet<COSDictionary>,
) {
    if (!visitedResources.add(resources.cosObject)) {
        return
    }

    if (unEmbedFonts) {
        unEmbedSafeStandardFonts(resources, visitedFonts)
    }

    val xObjectNames = resources.xObjectNames?.toList() ?: return
    for (name in xObjectNames) {
        val xObject = try {
            resources.getXObject(name)
        } catch (_: Exception) {
            continue
        } ?: continue

        when (xObject) {
            is PDImageXObject -> {
                val cosStream = xObject.cosObject
                if (processedImages.containsKey(cosStream)) {
                    val cachedReplacement = processedImages[cosStream]
                    if (cachedReplacement != null) {
                        resources.put(name, cachedReplacement)
                    }
                    continue
                }

                val replacement = tryCompressImage(
                    doc = doc,
                    image = xObject,
                    quality = quality,
                    scale = scale,
                )
                processedImages[cosStream] = replacement
                if (replacement != null) {
                    resources.put(name, replacement)
                }
            }

            is PDFormXObject -> {
                if (visitedForms.add(xObject.cosObject)) {
                    val formResources = xObject.resources
                    if (formResources != null) {
                        compressResources(
                            doc = doc,
                            resources = formResources,
                            quality = quality,
                            scale = scale,
                            unEmbedFonts = unEmbedFonts,
                            processedImages = processedImages,
                            visitedForms = visitedForms,
                            visitedResources = visitedResources,
                            visitedFonts = visitedFonts,
                        )
                    }
                }
            }
        }
    }
}

private fun tryCompressImage(
    doc: PDDocument,
    image: PDImageXObject,
    quality: Int,
    scale: Double,
): PDImageXObject? {
    // Preserve 1-bit stencil masks and 1-bit monochrome scans (CCITT/JBIG2) untouched.
    if (image.isStencil || image.bitsPerComponent == 1) {
        return null
    }

    val origWidth = image.width
    val origHeight = image.height
    if (origWidth < MIN_IMAGE_DIMENSION || origHeight < MIN_IMAGE_DIMENSION) {
        return null
    }

    val originalSize = getImageTotalStreamLength(image)
    if (scale >= 1.0 && originalSize in 1 until MIN_IMAGE_BYTES_WITHOUT_SCALE) {
        return null
    }

    val hasSoftMask = image.softMask != null
    val hasExplicitMask = image.cosObject.containsKey(COSName.MASK)
    val targetWidth = (origWidth * scale).roundToInt().coerceAtLeast(1)
    val targetHeight = (origHeight * scale).roundToInt().coerceAtLeast(1)

    var decodedBitmap: Bitmap? = null
    var scaledBitmap: Bitmap? = null
    var ownsDecodedBitmap = false

    return try {
        val subsampling = if (!hasSoftMask && !hasExplicitMask && scale <= 0.5) {
            floor(1.0 / scale).toInt().coerceAtLeast(1)
        } else {
            1
        }

        decodedBitmap = if (subsampling > 1) {
            ownsDecodedBitmap = true
            image.getImage(null, subsampling)
        } else {
            image.image
        }

        val sourceBitmap = decodedBitmap
        if (sourceBitmap == null || sourceBitmap.isRecycled) {
            return null
        }

        scaledBitmap = if (sourceBitmap.width != targetWidth || sourceBitmap.height != targetHeight) {
            Bitmap.createScaledBitmap(sourceBitmap, targetWidth, targetHeight, true)
        } else {
            sourceBitmap
        }

        if (scaledBitmap.isRecycled) {
            return null
        }

        val hasTransparency = hasSoftMask || hasExplicitMask || bitmapHasTransparency(scaledBitmap)

        val candidate: PDImageXObject = if (hasTransparency) {
            // Preserve exact alpha channel and edge colors via lossless FlateDecode + SMask.
            LosslessFactory.createFromImage(doc, scaledBitmap)
        } else {
            val jpegStream = ByteArrayOutputStream()
            val compressed = scaledBitmap.compress(Bitmap.CompressFormat.JPEG, quality, jpegStream)
            if (!compressed) {
                return null
            }
            val jpegBytes = jpegStream.toByteArray()
            if (originalSize > 0 && jpegBytes.size.toLong() >= originalSize) {
                return null
            }
            JPEGFactory.createFromStream(doc, ByteArrayInputStream(jpegBytes))
        }

        candidate.interpolate = image.interpolate

        val newSize = getImageTotalStreamLength(candidate)
        if (originalSize > 0 && newSize >= originalSize) {
            null
        } else {
            candidate
        }
    } catch (_: OutOfMemoryError) {
        null
    } catch (_: Exception) {
        null
    } finally {
        if (scaledBitmap != null && scaledBitmap !== decodedBitmap && !scaledBitmap.isRecycled) {
            scaledBitmap.recycle()
        }
        // Only recycle bitmaps we explicitly created via subsampling; avoid recycling
        // PDFBox's internal SoftReference-cached bitmap from `image.image`.
        if (ownsDecodedBitmap && decodedBitmap != null && !decodedBitmap.isRecycled) {
            decodedBitmap.recycle()
        }
    }
}

private fun getImageTotalStreamLength(image: PDImageXObject): Long {
    val mainLength = image.cosObject.length.coerceAtLeast(0L)
    val softMaskLength = try {
        image.softMask?.cosObject?.length?.coerceAtLeast(0L) ?: 0L
    } catch (_: Exception) {
        0L
    }
    return mainLength + softMaskLength
}

private fun bitmapHasTransparency(bitmap: Bitmap): Boolean {
    if (!bitmap.hasAlpha() || bitmap.isRecycled) {
        return false
    }
    val width = bitmap.width
    val height = bitmap.height
    val rowPixels = IntArray(width)
    for (y in 0 until height) {
        bitmap.getPixels(rowPixels, 0, width, 0, y, width, 1)
        for (x in 0 until width) {
            if ((rowPixels[x] ushr 24) < 0xFF) {
                return true
            }
        }
    }
    return false
}

/**
 * Safely un-embeds only non-subsetted PDF Standard 14 simple fonts.
 * Custom, subsetted, and Type0/CID (e.g. Arabic/CJK/Unicode) fonts are left untouched
 * so text rendering and glyph mappings are never damaged.
 */
private fun unEmbedSafeStandardFonts(
    resources: PDResources,
    visitedFonts: MutableSet<COSDictionary>,
) {
    val fontNames = resources.fontNames?.toList() ?: return
    for (fontName in fontNames) {
        val font = try {
            resources.getFont(fontName)
        } catch (_: Exception) {
            continue
        } ?: continue

        if (!visitedFonts.add(font.cosObject)) {
            continue
        }

        if (font is PDType0Font || font !is PDSimpleFont) {
            continue
        }

        val baseFontName = font.name ?: continue
        if (SUBSET_PREFIX_REGEX.matches(baseFontName) || baseFontName !in STANDARD_14_FONTS) {
            continue
        }

        val descriptor = font.fontDescriptor ?: continue
        val descriptorDict = descriptor.cosObject
        descriptorDict.removeItem(COSName.FONT_FILE)
        descriptorDict.removeItem(COSName.FONT_FILE2)
        descriptorDict.removeItem(COSName.FONT_FILE3)
    }
}
