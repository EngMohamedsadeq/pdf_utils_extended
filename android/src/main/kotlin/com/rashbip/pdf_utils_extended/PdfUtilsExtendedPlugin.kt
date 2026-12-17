package com.rashbip.pdf_utils_extended

import android.app.Activity
import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

class PdfUtilsExtendedPlugin : FlutterPlugin, MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private var applicationContext: Context? = null
    private var activity: Activity? = null
    private var coroutineScope: CoroutineScope? = null
    private val concurrencyLimit = Semaphore(permits = 2)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = flutterPluginBinding.applicationContext
        coroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "pdf_utils_extended")
        channel.setMethodCallHandler(this)
        PDFBoxResourceLoader.init(flutterPluginBinding.applicationContext)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "printPdf") {
            val currentActivity = this.activity
                ?: return result.error("NO_ACTIVITY", "Activity is null", null)
            val filePath = call.argument<String>("filePath") ?: ""
            val jobName = call.argument<String>("jobName") ?: "PDF Print Job"
            try {
                printPdfFile(filePath, jobName, currentActivity)
                result.success(null)
            } catch (e: Exception) {
                result.error("PDF_ERROR", e.message, e.stackTraceToString())
            }
            return
        }

        val appContext = this.applicationContext
            ?: return result.error("NO_CONTEXT", "Application context is null", null)

        when (call.method) {
            "getPageCount" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) {
                    val file = requireExistingFile(filePath)
                    PDDocument.load(file, password, createPdfMemoryUsageSetting(appContext)).use {
                        it.numberOfPages
                    }
                }
            }
            "initDoc", "getDocInfo" -> {
                val filePath = call.argument<String>("filePath") ?: call.argument<String>("path") ?: ""
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) {
                    val file = requireExistingFile(filePath)
                    PDDocument.load(file, password, createPdfMemoryUsageSetting(appContext)).use { doc ->
                        val info = doc.documentInformation
                        hashMapOf(
                            "length" to doc.numberOfPages,
                            "info" to hashMapOf(
                                "author" to (info?.author ?: ""),
                                "creationDate" to (info?.creationDate?.timeInMillis?.toString() ?: ""),
                                "modificationDate" to (info?.modificationDate?.timeInMillis?.toString() ?: ""),
                                "creator" to (info?.creator ?: ""),
                                "producer" to (info?.producer ?: ""),
                                "keywords" to (info?.keywords ?: ""),
                                "title" to (info?.title ?: ""),
                                "subject" to (info?.subject ?: "")
                            )
                        )
                    }
                }
            }
            "getDocPageText", "extractPageText" -> {
                val filePath = call.argument<String>("filePath") ?: call.argument<String>("path") ?: ""
                val pageNumber = call.argument<Int>("pageNumber") ?: call.argument<Int>("number") ?: 1
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) {
                    val file = requireExistingFile(filePath)
                    PDDocument.load(file, password, createPdfMemoryUsageSetting(appContext)).use { doc ->
                        if (pageNumber !in 1..doc.numberOfPages) {
                            throw IllegalArgumentException(
                                "Page number $pageNumber is out of range (1..${doc.numberOfPages})"
                            )
                        }
                        val stripper = PDFTextStripper().apply {
                            startPage = pageNumber
                            endPage = pageNumber
                        }
                        stripper.getText(doc)
                    }
                }
            }
            "getDocText", "extractFullText" -> {
                val filePath = call.argument<String>("filePath") ?: call.argument<String>("path") ?: ""
                val pageNumbers = call.argument<List<Int>>("pageNumbers")
                    ?: call.argument<List<Int>>("missingPagesNumbers")
                    ?: emptyList()
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) {
                    val file = requireExistingFile(filePath)
                    PDDocument.load(file, password, createPdfMemoryUsageSetting(appContext)).use { doc ->
                        val totalPages = doc.numberOfPages
                        val stripper = PDFTextStripper()
                        if (pageNumbers.isEmpty()) {
                            listOf(stripper.getText(doc))
                        } else {
                            pageNumbers.map { pageNum ->
                                if (pageNum !in 1..totalPages) {
                                    throw IllegalArgumentException(
                                        "Page number $pageNum is out of range (1..$totalPages)"
                                    )
                                }
                                stripper.startPage = pageNum
                                stripper.endPage = pageNum
                                stripper.getText(doc)
                            }
                        }
                    }
                }
            }
            "nativeImagesToPdf" -> {
                val imagesPath = call.argument<List<String>>("imagesPath") ?: emptyList()
                val createSingle = call.argument<Boolean>("createSingle") ?: true
                executeInBackground(result) { getPdfsFromImages(imagesPath, createSingle, appContext) }
            }
            "mergePdfs" -> {
                val filesPath = call.argument<List<String>>("filesPath") ?: emptyList()
                executeInBackground(result) { getMergedPDFPath(filesPath, appContext) }
            }
            "splitPdfByPageCount" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val pageCount = call.argument<Int>("pageCount") ?: 1
                executeInBackground(result) { getSplitPDFPathsByPageCount(filePath, pageCount, appContext) }
            }
            "splitPdfByPageNumbers" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val pageNumbers = call.argument<List<Int>>("pageNumbers") ?: emptyList()
                executeInBackground(result) { getSplitPDFPathsByPageNumbers(filePath, pageNumbers, appContext) }
            }
            "addPage" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val insertPath = call.argument<String>("insertPath") ?: ""
                val index = call.argument<Int>("index") ?: 0
                executeInBackground(result) { insertPageToPdf(filePath, insertPath, index, appContext) }
            }
            "addPageNumbers" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val customText = call.argument<String>("customText")
                val imagePath = call.argument<String>("imagePath")
                val fontSize = call.argument<Double>("fontSize") ?: 12.0
                val placementStr = call.argument<String>("placement") ?: "BOTTOM_CENTER"
                val placement = runCatching<TextPlacement> {
                    TextPlacement.valueOf(placementStr)
                }.getOrDefault(TextPlacement.BOTTOM_CENTER)
                val pages = call.argument<List<Int>>("pages")
                executeInBackground(result) {
                    addPageNumbersToPdf(filePath, customText, imagePath, fontSize.toFloat(), placement, pages, appContext)
                }
            }
            "addWatermark" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val text = call.argument<String>("text") ?: ""
                val imagePath = call.argument<String>("imagePath")
                val fontSize = call.argument<Double>("fontSize") ?: 40.0
                val color = call.argument<String>("color") ?: "#000000"
                val backgroundColor = call.argument<String>("backgroundColor")
                val opacity = call.argument<Double>("opacity") ?: 0.5
                val placementStr = call.argument<String>("placement") ?: "CENTER"
                val placement = runCatching<WatermarkPlacement> {
                    WatermarkPlacement.valueOf(placementStr)
                }.getOrDefault(WatermarkPlacement.CENTER)
                val x = call.argument<Double>("x")
                val y = call.argument<Double>("y")

                executeInBackground(result) {
                    getWatermarkedPDFPath(
                        filePath, text, imagePath, fontSize.toFloat(),
                        color, backgroundColor, opacity.toFloat(),
                        placement, x?.toFloat(), y?.toFloat(), appContext
                    )
                }
            }
            "removeBlankPages" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                executeInBackground(result) { removeBlankPagesFromPdf(filePath, appContext) }
            }
            "resizePdf" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val width = call.argument<Double>("width") ?: 595.0
                val height = call.argument<Double>("height") ?: 842.0
                val pages = call.argument<List<Int>>("pages")
                executeInBackground(result) {
                    resizePdfPages(filePath, width.toFloat(), height.toFloat(), pages, appContext)
                }
            }
            "handlePageManipulation" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val reorder = call.argument<List<Int>>("reorder") ?: emptyList()
                val delete = call.argument<List<Int>>("delete") ?: emptyList()
                val rotate = call.argument<List<Map<String, Int>>>("rotate") ?: emptyList()
                val rotateList = rotate.map {
                    PageRotationInfo(it["pageNumber"] ?: 0, it["rotationAngle"] ?: 0)
                }
                executeInBackground(result) {
                    getPDFPageRotatorDeleterReorder(filePath, reorder, delete, rotateList, appContext)
                }
            }
            "compressPdf" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val quality = call.argument<Int>("quality") ?: 80
                val scale = call.argument<Double>("scale") ?: 1.0
                val unEmbedFonts = call.argument<Boolean>("unEmbedFonts") ?: false
                executeInBackground(result) {
                    getCompressedPDFPath(filePath, quality, scale, appContext, unEmbedFonts)
                }
            }
            "encryptPdf" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val userPassword = call.argument<String>("userPassword") ?: ""
                val ownerPassword = call.argument<String>("ownerPassword") ?: ""
                val perms = call.argument<Map<String, Boolean>>("permissions") ?: emptyMap()
                executeInBackground(result) {
                    getPdfEncrypted(
                        path = filePath,
                        owner = ownerPassword,
                        user = userPassword,
                        allowPrinting = perms["allowPrinting"] ?: true,
                        allowModifyContents = perms["allowModifyContents"] ?: true,
                        allowCopy = perms["allowCopy"] ?: true,
                        context = appContext,
                        allowModifyAnnotations = perms["allowModifyAnnotations"] ?: true,
                        allowFillIn = perms["allowFillIn"] ?: true,
                        allowScreenReaders = perms["allowScreenReaders"] ?: true,
                        allowAssembly = perms["allowAssembly"] ?: true,
                        allowDegradedPrinting = perms["allowDegradedPrinting"] ?: true,
                        useAes128 = perms["aes128"] ?: true,
                    )
                }
            }
            "decryptPdf" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) { getPdfDecrypted(filePath, password, appContext) }
            }
            "getValidityAndProtection" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val password = call.argument<String>("password") ?: ""
                executeInBackground(result) { getPdfValidityAndProtection(filePath, password, appContext) }
            }
            "getPagesSize" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                executeInBackground(result) { getPDFPagesSize(filePath, appContext) }
            }
            "pdfToImages" -> {
                val pdfPath = call.argument<String>("inputPath") ?: ""
                val outputDirectory = call.argument<String>("outputDirectory") ?: ""
                val configMap = call.argument<Map<String, Any?>>("config")
                executeInBackground(result) {
                    PdfToImageHelper.pdfToImages(pdfPath, outputDirectory, PdfToImagesConfig(configMap))
                }
            }
            "pdfToLongImage" -> {
                val pdfPath = call.argument<String>("inputPath") ?: ""
                val outputPath = call.argument<String>("outputPath") ?: ""
                val configMap = call.argument<Map<String, Any?>>("config")
                executeInBackground(result) {
                    PdfToImageHelper.pdfToLongImage(pdfPath, outputPath, PdfToImagesConfig(configMap))
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun executeInBackground(result: MethodChannel.Result, block: suspend () -> Any?) {
        val scope = coroutineScope
        if (scope == null) {
            result.error("DETACHED", "Plugin is not attached to Flutter engine", null)
            return
        }
        scope.launch {
            try {
                val data = concurrencyLimit.withPermit {
                    withContext(Dispatchers.IO) { block() }
                }
                result.success(data)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                result.error("PDF_ERROR", e.message, e.stackTraceToString())
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        coroutineScope?.cancel()
        coroutineScope = null
        applicationContext = null
        activity = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}
