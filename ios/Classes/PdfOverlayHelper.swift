import CoreGraphics
import CoreText
import Foundation
import PDFKit
import UIKit

enum WatermarkPlacement: String {
    case TOP_LEFT, TOP_CENTER, TOP_RIGHT
    case CENTER_LEFT, CENTER, CENTER_RIGHT
    case BOTTOM_LEFT, BOTTOM_CENTER, BOTTOM_RIGHT
    case CUSTOM
}

enum TextPlacement: String {
    case TOP_LEFT, TOP_CENTER, TOP_RIGHT
    case BOTTOM_LEFT, BOTTOM_CENTER, BOTTOM_RIGHT
}

private let pdfPaintCallback: CGPDFOperatorCallback = { _, info in
    guard let info = info else { return }
    info.assumingMemoryBound(to: Bool.self).pointee = true
}

enum PdfOverlayHelper {

    // MARK: - Watermark

    static func addWatermark(
        filePath: String,
        text: String,
        imagePath: String?,
        fontSize: CGFloat,
        colorHex: String,
        backgroundColorHex: String?,
        opacity: CGFloat,
        placement: WatermarkPlacement,
        customX: CGFloat?,
        customY: CGFloat?
    ) throws -> String {
        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let safeFontSize = max(1.0, fontSize)
        let safeOpacity = max(0.0, min(opacity, 1.0))

        let textColor = PdfUtilsHelpers.parseHexColor(colorHex, defaultColor: .black)
        let bgColor = backgroundColorHex.flatMap { str -> UIColor? in
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : PdfUtilsHelpers.parseHexColor(trimmed, defaultColor: .clear)
        }

        let hasImageToken = text.contains("{image}")
        let shouldDrawImage = imagePath != nil && !(imagePath!.isEmpty) && (hasImageToken || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let watermarkImage: CGImage? = shouldDrawImage ? UIImage(contentsOfFile: imagePath!)?.cgImage : nil

        let scaledImageWidth: CGFloat
        if let cgImg = watermarkImage, cgImg.height > 0 {
            scaledImageWidth = CGFloat(cgImg.width) * (safeFontSize / CGFloat(cgImg.height))
        } else {
            scaledImageWidth = 0
        }

        let sanitizedText = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        let prefix: String
        let suffix: String
        if hasImageToken {
            let parts = sanitizedText.components(separatedBy: "{image}")
            prefix = parts.first ?? ""
            suffix = parts.count > 1 ? parts.dropFirst().joined(separator: "") : ""
        } else {
            prefix = sanitizedText
            suffix = ""
        }

        let font = UIFont.boldSystemFont(ofSize: safeFontSize)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
        ]
        let prefixLine = prefix.isEmpty ? nil : CTLineCreateWithAttributedString(NSAttributedString(string: prefix, attributes: attrs))
        let suffixLine = suffix.isEmpty ? nil : CTLineCreateWithAttributedString(NSAttributedString(string: suffix, attributes: attrs))

        let prefixWidth = prefixLine.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
        let suffixWidth = suffixLine.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
        let totalWidth = prefixWidth + scaledImageWidth + suffixWidth

        let resultDoc = PDFDocument()
        for idx in 0..<sourceDoc.pageCount {
            guard let sourcePage = sourceDoc.page(at: idx) else { continue }
            let overlaidPage = try renderPageWithOverlay(sourcePage: sourcePage) { ctx, box in
                let width = box.width
                let height = box.height
                let margin: CGFloat = 50.0

                let relPos: CGPoint
                switch placement {
                case .TOP_LEFT: relPos = CGPoint(x: margin, y: height - margin - safeFontSize)
                case .TOP_CENTER: relPos = CGPoint(x: (width - totalWidth) / 2.0, y: height - margin - safeFontSize)
                case .TOP_RIGHT: relPos = CGPoint(x: width - totalWidth - margin, y: height - margin - safeFontSize)
                case .CENTER_LEFT: relPos = CGPoint(x: margin, y: (height - safeFontSize) / 2.0)
                case .CENTER: relPos = CGPoint(x: (width - totalWidth) / 2.0, y: (height - safeFontSize) / 2.0)
                case .CENTER_RIGHT: relPos = CGPoint(x: width - totalWidth - margin, y: (height - safeFontSize) / 2.0)
                case .BOTTOM_LEFT: relPos = CGPoint(x: margin, y: margin)
                case .BOTTOM_CENTER: relPos = CGPoint(x: (width - totalWidth) / 2.0, y: margin)
                case .BOTTOM_RIGHT: relPos = CGPoint(x: width - totalWidth - margin, y: margin)
                case .CUSTOM: relPos = CGPoint(x: customX ?? 0, y: customY ?? 0)
                }

                let x = box.origin.x + relPos.x
                let y = box.origin.y + relPos.y

                ctx.saveGState()
                ctx.setAlpha(safeOpacity)

                if let bgColor = bgColor, totalWidth > 0 {
                    ctx.setFillColor(bgColor.cgColor)
                    ctx.fill(CGRect(x: x - 5.0, y: y - 5.0, width: totalWidth + 10.0, height: safeFontSize + 10.0))
                }

                if let line = prefixLine {
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: x, y: y)
                    CTLineDraw(line, ctx)
                }

                if let cgImg = watermarkImage, scaledImageWidth > 0 {
                    let imgRect = CGRect(x: x + prefixWidth, y: y, width: scaledImageWidth, height: safeFontSize)
                    ctx.draw(cgImg, in: imgRect)
                }

                if let line = suffixLine {
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: x + prefixWidth + scaledImageWidth, y: y)
                    CTLineDraw(line, ctx)
                }

                ctx.restoreGState()
            }
            resultDoc.insert(overlaidPage, at: resultDoc.pageCount)
        }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "watermarked_")
        guard resultDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    // MARK: - Page Numbering

    static func addPageNumbers(
        filePath: String,
        customText: String?,
        imagePath: String?,
        fontSize: CGFloat,
        placement: TextPlacement,
        pagesIndex: [Int]?
    ) throws -> String {
        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let totalPages = sourceDoc.pageCount
        let safeFontSize = max(1.0, fontSize)
        let targetSet = pagesIndex.map { Set($0) }

        let shouldEmbedImage = imagePath != nil && !(imagePath!.isEmpty) && (customText?.contains("{image}") == true)
        let logoImage: CGImage? = shouldEmbedImage ? UIImage(contentsOfFile: imagePath!)?.cgImage : nil
        let scaledImageWidth: CGFloat
        if let cgImg = logoImage, cgImg.height > 0 {
            scaledImageWidth = CGFloat(cgImg.width) * (safeFontSize / CGFloat(cgImg.height))
        } else {
            scaledImageWidth = 0
        }

        let font = UIFont.systemFont(ofSize: safeFontSize)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.black,
        ]

        let resultDoc = PDFDocument()
        for idx in 0..<totalPages {
            guard let sourcePage = sourceDoc.page(at: idx) else { continue }
            let pageNumber = idx + 1

            if targetSet == nil || targetSet!.contains(pageNumber) {
                let rawText = customText ?? "Page \(pageNumber) of \(totalPages)"
                let processedText = rawText
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "{n}", with: "\(pageNumber)")
                    .replacingOccurrences(of: "{total}", with: "\(totalPages)")

                let prefix: String
                let suffix: String
                if processedText.contains("{image}") {
                    let parts = processedText.components(separatedBy: "{image}")
                    prefix = parts.first ?? ""
                    suffix = parts.count > 1 ? parts.dropFirst().joined(separator: "") : ""
                } else {
                    prefix = processedText
                    suffix = ""
                }

                let prefixLine = prefix.isEmpty ? nil : CTLineCreateWithAttributedString(NSAttributedString(string: prefix, attributes: attrs))
                let suffixLine = suffix.isEmpty ? nil : CTLineCreateWithAttributedString(NSAttributedString(string: suffix, attributes: attrs))
                let prefixWidth = prefixLine.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
                let suffixWidth = suffixLine.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
                let totalWidth = prefixWidth + scaledImageWidth + suffixWidth

                let overlaidPage = try renderPageWithOverlay(sourcePage: sourcePage) { ctx, box in
                    let width = box.width
                    let height = box.height
                    let margin: CGFloat = 30.0

                    let relPos: CGPoint
                    switch placement {
                    case .TOP_LEFT: relPos = CGPoint(x: margin, y: height - margin - safeFontSize)
                    case .TOP_CENTER: relPos = CGPoint(x: (width - totalWidth) / 2.0, y: height - margin - safeFontSize)
                    case .TOP_RIGHT: relPos = CGPoint(x: width - totalWidth - margin, y: height - margin - safeFontSize)
                    case .BOTTOM_LEFT: relPos = CGPoint(x: margin, y: margin)
                    case .BOTTOM_CENTER: relPos = CGPoint(x: (width - totalWidth) / 2.0, y: margin)
                    case .BOTTOM_RIGHT: relPos = CGPoint(x: width - totalWidth - margin, y: margin)
                    }

                    let baseX = box.origin.x + relPos.x
                    let baseY = box.origin.y + relPos.y

                    ctx.saveGState()
                    if let line = prefixLine {
                        ctx.textMatrix = .identity
                        ctx.textPosition = CGPoint(x: baseX, y: baseY)
                        CTLineDraw(line, ctx)
                    }
                    if let cgImg = logoImage, scaledImageWidth > 0 {
                        ctx.draw(cgImg, in: CGRect(x: baseX + prefixWidth, y: baseY, width: scaledImageWidth, height: safeFontSize))
                    }
                    if let line = suffixLine {
                        ctx.textMatrix = .identity
                        ctx.textPosition = CGPoint(x: baseX + prefixWidth + scaledImageWidth, y: baseY)
                        CTLineDraw(line, ctx)
                    }
                    ctx.restoreGState()
                }
                resultDoc.insert(overlaidPage, at: resultDoc.pageCount)
            } else if let copy = sourcePage.copy() as? PDFPage {
                resultDoc.insert(copy, at: resultDoc.pageCount)
            }
        }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "numbered_")
        guard resultDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    // MARK: - Blank Page Removal

    static func removeBlankPages(filePath: String) throws -> String? {
        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let resultDoc = PDFDocument()

        for idx in 0..<sourceDoc.pageCount {
            guard let page = sourceDoc.page(at: idx) else { continue }
            let hasText = !(page.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let hasAnnotations = !page.annotations.isEmpty
            let hasGraphics = page.pageRef.map { hasVisibleGraphicsOrVectorContent(cgPage: $0) } ?? false

            if hasText || hasAnnotations || hasGraphics {
                if let copy = page.copy() as? PDFPage {
                    resultDoc.insert(copy, at: resultDoc.pageCount)
                }
            }
        }

        guard resultDoc.pageCount > 0 else { return nil }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "cleaned_")
        guard resultDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    // MARK: - Native System Printing

    static func printPdf(filePath: String, jobName: String, completion: @escaping (Error?) -> Void) {
        let fileURL: URL
        do {
            fileURL = try PdfUtilsHelpers.requireExistingFile(filePath)
        } catch {
            completion(error)
            return
        }

        DispatchQueue.main.async {
            guard UIPrintInteractionController.canPrint(fileURL) else {
                completion(PdfPluginError.unsupported("This file cannot be printed on iOS"))
                return
            }

            let controller = UIPrintInteractionController.shared
            let printInfo = UIPrintInfo(dictionary: nil)
            printInfo.outputType = .general
            printInfo.jobName = jobName.isEmpty ? "PDF Print Job" : jobName
            controller.printInfo = printInfo
            controller.printingItem = fileURL

            controller.present(animated: true) { _, _, error in
                completion(error)
            }
        }
    }

    // MARK: - Private Helpers

    private static func renderPageWithOverlay(
        sourcePage: PDFPage,
        drawOverlay: (CGContext, CGRect) -> Void
    ) throws -> PDFPage {
        return try autoreleasepool {
            guard let cgPage = sourcePage.pageRef else {
                throw PdfPluginError.pdfContextFailed
            }

            var mediaBox = sourcePage.bounds(for: .mediaBox)
            let cropBox = sourcePage.bounds(for: .cropBox)
            let data = NSMutableData()

            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
            else {
                throw PdfPluginError.pdfContextFailed
            }

            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.drawPDFPage(cgPage)
            ctx.restoreGState()

            drawOverlay(ctx, cropBox)

            ctx.endPDFPage()
            ctx.closePDF()

            guard let tempDoc = PDFDocument(data: data as Data),
                  let newPage = tempDoc.page(at: 0)
            else {
                throw PdfPluginError.pdfContextFailed
            }
            newPage.rotation = sourcePage.rotation
            PdfUtilsHelpers.copyAnnotations(from: sourcePage, to: newPage)
            return newPage
        }
    }

    private static func hasVisibleGraphicsOrVectorContent(cgPage: CGPDFPage) -> Bool {
        // 1. Check Resources -> XObject dictionary
        if let dict = cgPage.dictionary {
            var resourcesDict: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dict, "Resources", &resourcesDict),
               let res = resourcesDict {
                var xObjDict: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(res, "XObject", &xObjDict),
                   let xObj = xObjDict,
                   CGPDFDictionaryGetCount(xObj) > 0 {
                    return true
                }
            }
        }

        // 2. Scan content stream for visible vector paint / shading / inline image operators
        guard let table = CGPDFOperatorTableCreate() else { return false }
        let paintOps = ["S", "s", "f", "F", "f*", "B", "B*", "b", "b*", "Do", "sh", "BI"]
        for op in paintOps {
            CGPDFOperatorTableSetCallback(table, op, pdfPaintCallback)
        }

        var foundPaint = false
        let contentStream = CGPDFContentStreamCreateWithPage(cgPage)
        defer { CGPDFContentStreamRelease(contentStream) }

        withUnsafeMutablePointer(to: &foundPaint) { flagPtr in
            let scanner = CGPDFScannerCreate(contentStream, table, flagPtr)
            CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
        }
        return foundPaint
    }
}
