import Flutter
import PDFKit
import UIKit

public class PdfUtilsExtendedPlugin: NSObject, FlutterPlugin {
    private let pdfLocker = PdfLocker()
    private let pdfMerger = PdfMerger()
    private let workerQueue = DispatchQueue(
        label: "com.rashbip.pdf_utils_extended.worker",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let concurrencyLimit = DispatchSemaphore(value: 2)

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "pdf_utils_extended",
            binaryMessenger: registrar.messenger()
        )
        let instance = PdfUtilsExtendedPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]

        switch call.method {
        case "getPlatformVersion":
            result("iOS " + UIDevice.current.systemVersion)

        case "getPageCount":
            let filePath = args["filePath"] as? String ?? ""
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                let doc = try PdfUtilsHelpers.openDocument(path: filePath, password: password)
                return doc.pageCount
            }

        case "initDoc", "getDocInfo":
            let filePath = (args["filePath"] as? String) ?? (args["path"] as? String) ?? ""
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                let doc = try PdfUtilsHelpers.openDocument(path: filePath, password: password)
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

                let attrs = doc.documentAttributes ?? [:]
                let creationDate = (attrs[PDFDocumentAttribute.creationDateAttribute] as? Date)
                    .map { dateFormatter.string(from: $0) } ?? ""
                let modificationDate = (attrs[PDFDocumentAttribute.modificationDateAttribute] as? Date)
                    .map { dateFormatter.string(from: $0) } ?? ""

                let keywordsStr: String
                if let keywords = attrs[PDFDocumentAttribute.keywordsAttribute] as? [String] {
                    keywordsStr = keywords.joined(separator: ", ")
                } else {
                    keywordsStr = (attrs[PDFDocumentAttribute.keywordsAttribute] as? String) ?? ""
                }

                let info: [String: Any] = [
                    "author": (attrs[PDFDocumentAttribute.authorAttribute] as? String) ?? "",
                    "creationDate": creationDate,
                    "modificationDate": modificationDate,
                    "creator": (attrs[PDFDocumentAttribute.creatorAttribute] as? String) ?? "",
                    "producer": (attrs[PDFDocumentAttribute.producerAttribute] as? String) ?? "",
                    "keywords": keywordsStr,
                    "title": (attrs[PDFDocumentAttribute.titleAttribute] as? String) ?? "",
                    "subject": (attrs[PDFDocumentAttribute.subjectAttribute] as? String) ?? "",
                ]
                return ["length": doc.pageCount, "info": info]
            }

        case "getDocPageText", "extractPageText":
            let filePath = (args["filePath"] as? String) ?? (args["path"] as? String) ?? ""
            let pageNumber = (args["pageNumber"] as? NSNumber)?.intValue
                ?? (args["number"] as? NSNumber)?.intValue
                ?? 1
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                let doc = try PdfUtilsHelpers.openDocument(path: filePath, password: password)
                guard pageNumber >= 1 && pageNumber <= doc.pageCount,
                      let page = doc.page(at: pageNumber - 1)
                else {
                    throw PdfPluginError.invalidPageRange(
                        "Page number \(pageNumber) is out of range (1..\(doc.pageCount))"
                    )
                }
                return page.string ?? ""
            }

        case "getDocText", "extractFullText":
            let filePath = (args["filePath"] as? String) ?? (args["path"] as? String) ?? ""
            let rawPages = (args["pageNumbers"] as? [Any]) ?? (args["missingPagesNumbers"] as? [Any]) ?? []
            let pageNumbers = rawPages.compactMap { ($0 as? NSNumber)?.intValue }
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                let doc = try PdfUtilsHelpers.openDocument(path: filePath, password: password)
                if pageNumbers.isEmpty {
                    return [doc.string ?? ""]
                }
                var texts: [String] = []
                texts.reserveCapacity(pageNumbers.count)
                for pageNum in pageNumbers {
                    guard pageNum >= 1 && pageNum <= doc.pageCount,
                          let page = doc.page(at: pageNum - 1)
                    else {
                        throw PdfPluginError.invalidPageRange(
                            "Page number \(pageNum) is out of range (1..\(doc.pageCount))"
                        )
                    }
                    texts.append(page.string ?? "")
                }
                return texts
            }

        case "nativeImagesToPdf":
            let imagesPath = args["imagesPath"] as? [String] ?? []
            let createSingle = args["createSingle"] as? Bool ?? true
            executeInBackground(result: result) {
                try ImagesToPdfHelper.imagesToPdfs(imagesPath: imagesPath, createSingle: createSingle)
            }

        case "mergePdfs":
            let filesPath = args["filesPath"] as? [String] ?? []
            executeInBackground(result: result) {
                try self.pdfMerger.mergePdfs(filesPath: filesPath)
            }

        case "splitPdfByPageCount":
            let filePath = args["filePath"] as? String ?? ""
            let pageCount = (args["pageCount"] as? NSNumber)?.intValue ?? 1
            executeInBackground(result: result) {
                try self.pdfMerger.splitPdfByPageCount(filePath: filePath, pageCount: pageCount)
            }

        case "splitPdfByPageNumbers":
            let filePath = args["filePath"] as? String ?? ""
            let pageNumbers = (args["pageNumbers"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            executeInBackground(result: result) {
                try self.pdfMerger.splitPdfByPageNumbers(filePath: filePath, pageNumbers: pageNumbers)
            }

        case "handlePageManipulation":
            let filePath = args["filePath"] as? String ?? ""
            let reorder = (args["reorder"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            let delete = (args["delete"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            let rawRotate = args["rotate"] as? [[String: Any]] ?? []
            let rotateList = rawRotate.map { item in
                PageRotationInfo(
                    pageNumber: (item["pageNumber"] as? NSNumber)?.intValue ?? 0,
                    rotationAngle: (item["rotationAngle"] as? NSNumber)?.intValue ?? 0
                )
            }
            executeInBackground(result: result) {
                try self.pdfMerger.manipulatePages(
                    filePath: filePath,
                    reorder: reorder,
                    delete: delete,
                    rotate: rotateList
                )
            }

        case "addPage":
            let filePath = args["filePath"] as? String ?? ""
            let insertPath = args["insertPath"] as? String ?? ""
            let index = (args["index"] as? NSNumber)?.intValue ?? 0
            executeInBackground(result: result) {
                try self.pdfMerger.insertPage(sourcePath: filePath, insertPath: insertPath, index: index)
            }

        case "resizePdf":
            let filePath = args["filePath"] as? String ?? ""
            let width = (args["width"] as? NSNumber)?.doubleValue ?? 595.0
            let height = (args["height"] as? NSNumber)?.doubleValue ?? 842.0
            let pages = (args["pages"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }
            executeInBackground(result: result) {
                try self.pdfMerger.resizePdf(
                    filePath: filePath,
                    targetWidth: CGFloat(width),
                    targetHeight: CGFloat(height),
                    pagesIndex: pages
                )
            }

        case "removeBlankPages":
            let filePath = args["filePath"] as? String ?? ""
            executeInBackground(result: result) {
                try PdfOverlayHelper.removeBlankPages(filePath: filePath)
            }

        case "compressPdf":
            let filePath = args["filePath"] as? String ?? ""
            let quality = (args["quality"] as? NSNumber)?.intValue ?? 80
            let scale = (args["scale"] as? NSNumber)?.doubleValue ?? 1.0
            let unEmbedFonts = args["unEmbedFonts"] as? Bool ?? false
            executeInBackground(result: result) {
                try PdfCompressor.compressPdf(
                    path: filePath,
                    quality: quality,
                    scale: scale,
                    unEmbedFonts: unEmbedFonts
                )
            }

        case "addWatermark":
            let filePath = args["filePath"] as? String ?? ""
            let text = args["text"] as? String ?? ""
            let imagePath = args["imagePath"] as? String
            let fontSize = (args["fontSize"] as? NSNumber)?.doubleValue ?? 40.0
            let color = args["color"] as? String ?? "#000000"
            let backgroundColor = args["backgroundColor"] as? String
            let opacity = (args["opacity"] as? NSNumber)?.doubleValue ?? 0.5
            let placementStr = args["placement"] as? String ?? "CENTER"
            let placement = WatermarkPlacement(rawValue: placementStr) ?? .CENTER
            let customX = (args["x"] as? NSNumber)?.doubleValue.map { CGFloat($0) }
            let customY = (args["y"] as? NSNumber)?.doubleValue.map { CGFloat($0) }
            executeInBackground(result: result) {
                try PdfOverlayHelper.addWatermark(
                    filePath: filePath,
                    text: text,
                    imagePath: imagePath,
                    fontSize: CGFloat(fontSize),
                    colorHex: color,
                    backgroundColorHex: backgroundColor,
                    opacity: CGFloat(opacity),
                    placement: placement,
                    customX: customX,
                    customY: customY
                )
            }

        case "addPageNumbers":
            let filePath = args["filePath"] as? String ?? ""
            let customText = args["customText"] as? String
            let imagePath = args["imagePath"] as? String
            let fontSize = (args["fontSize"] as? NSNumber)?.doubleValue ?? 12.0
            let placementStr = args["placement"] as? String ?? "BOTTOM_CENTER"
            let placement = TextPlacement(rawValue: placementStr) ?? .BOTTOM_CENTER
            let pages = (args["pages"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }
            executeInBackground(result: result) {
                try PdfOverlayHelper.addPageNumbers(
                    filePath: filePath,
                    customText: customText,
                    imagePath: imagePath,
                    fontSize: CGFloat(fontSize),
                    placement: placement,
                    pagesIndex: pages
                )
            }

        case "printPdf":
            let filePath = args["filePath"] as? String ?? ""
            let jobName = args["jobName"] as? String ?? "PDF Print Job"
            PdfOverlayHelper.printPdf(filePath: filePath, jobName: jobName) { error in
                if let error = error {
                    result(FlutterError(code: "PDF_ERROR", message: error.localizedDescription, details: nil))
                } else {
                    result(nil)
                }
            }

        case "encryptPdf":
            let filePath = args["filePath"] as? String ?? ""
            let userPassword = args["userPassword"] as? String ?? ""
            let ownerPassword = args["ownerPassword"] as? String ?? ""
            let perms = args["permissions"] as? [String: Bool] ?? [:]
            let allowPrinting = perms["allowPrinting"] ?? true
            let allowCopy = perms["allowCopy"] ?? true
            executeInBackground(result: result) {
                try self.pdfLocker.encryptPdf(
                    filePath: filePath,
                    ownerPassword: ownerPassword,
                    userPassword: userPassword,
                    allowPrinting: allowPrinting,
                    allowCopy: allowCopy
                )
            }

        case "decryptPdf":
            let filePath = args["filePath"] as? String ?? ""
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                try self.pdfLocker.decryptPdf(filePath: filePath, password: password)
            }

        case "getValidityAndProtection":
            let filePath = args["filePath"] as? String ?? ""
            let password = args["password"] as? String ?? ""
            executeInBackground(result: result) {
                self.pdfLocker.getValidityAndProtection(filePath: filePath, password: password)
            }

        case "getPagesSize":
            let filePath = args["filePath"] as? String ?? ""
            executeInBackground(result: result) {
                try self.pdfLocker.getPagesSize(filePath: filePath)
            }

        case "pdfToImages":
            let inputPath = args["inputPath"] as? String ?? ""
            let outputDirectory = args["outputDirectory"] as? String ?? ""
            let config = PdfToImagesConfig(from: args["config"] as? [String: Any])
            executeInBackground(result: result) {
                try PdfToImageHelper.pdfToImages(
                    inputPath: inputPath,
                    outputDirectory: outputDirectory,
                    config: config
                )
            }

        case "pdfToLongImage":
            let inputPath = args["inputPath"] as? String ?? ""
            let outputPath = args["outputPath"] as? String ?? ""
            let config = PdfToImagesConfig(from: args["config"] as? [String: Any])
            executeInBackground(result: result) {
                try PdfToImageHelper.pdfToLongImage(
                    inputPath: inputPath,
                    outputPath: outputPath,
                    config: config
                )
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func executeInBackground(
        result: @escaping FlutterResult,
        block: @escaping () throws -> Any?
    ) {
        workerQueue.async {
            self.concurrencyLimit.wait()
            defer { self.concurrencyLimit.signal() }
            do {
                let value = try autoreleasepool { try block() }
                DispatchQueue.main.async {
                    result(value)
                }
            } catch {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: "PDF_ERROR",
                        message: error.localizedDescription,
                        details: nil
                    ))
                }
            }
        }
    }
}
