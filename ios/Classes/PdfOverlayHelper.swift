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

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "watermarked_")
        try streamDocumentWithOverlay(sourceDoc: sourceDoc, outURL: outURL) { _, ctx, box in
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

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "numbered_")
        try streamDocumentWithOverlay(sourceDoc: sourceDoc, outURL: outURL) { _, ctx, box in
            let pageNumber = idx + 1
            guard targetSet == nil || targetSet!.contains(pageNumber) else { return }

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
        return outURL.path
    }

    // MARK: - Blank Page Removal

    static func removeBlankPages(filePath: String) throws -> String? {
        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let resultDoc = PDFDocument()

        for idx in 0..<sourceDoc.pageCount {
            autoreleasepool {
                guard let page = sourceDoc.page(at: idx) else { return }
                // Short-circuit cheap metadata/XObject checks before expensive text/content scanning.
                let hasContent = !page.annotations.isEmpty ||
                    (page.pageRef.map { hasXObjectResources(cgPage: $0) } ?? false) ||
                    !(page.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ||
                    (page.pageRef.map { hasVectorPaintOperators(cgPage: $0) } ?? false)

                if hasContent, let copy = page.copy() as? PDFPage {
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

    /// Streams every page directly to disk via `CGPDFContext` inside `autoreleasepool`
    /// to maintain O(1) memory usage on large PDFs, preserving page rotations and links/annotations.
    private static func streamDocumentWithOverlay(
        sourceDoc: PDFDocument,
        outURL: URL,
        drawOverlay: (Int, CGContext, CGRect) -> Void
    ) throws {
        var hasAnyAnnotations = false
        var hasAnyRotation = false

        guard let consumer = CGDataConsumer(url: outURL as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil)
        else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.pdfContextFailed
        }

        for idx in 0..<sourceDoc.pageCount {
            autoreleasepool {
                guard let sourcePage = sourceDoc.page(at: idx),
                      let cgPage = sourcePage.pageRef
                else { return }

                if !sourcePage.annotations.isEmpty { hasAnyAnnotations = true }
                if sourcePage.rotation != 0 { hasAnyRotation = true }

                var mediaBox = sourcePage.bounds(for: .mediaBox)
                let cropBox = sourcePage.bounds(for: .cropBox)

                ctx.beginPage(mediaBox: &mediaBox)
                ctx.saveGState()
                ctx.drawPDFPage(cgPage)
                ctx.restoreGState()

                drawOverlay(idx, ctx, cropBox)
                ctx.endPage()
            }
        }
        ctx.closePDF()

        guard FileManager.default.fileExists(atPath: outURL.path) else {
            throw PdfPluginError.writeFailed(outURL.path)
        }

        // Only re-open via PDFKit if we need to restore page rotations or annotations/links.
        if hasAnyAnnotations || hasAnyRotation {
            if let outDoc = PDFDocument(url: outURL) {
                let count = min(sourceDoc.pageCount, outDoc.pageCount)
                for idx in 0..<count {
                    if let src = sourceDoc.page(at: idx), let dst = outDoc.page(at: idx) {
                        if src.rotation != 0 {
                            dst.rotation = src.rotation
                        }
                        if !src.annotations.isEmpty {
                            PdfUtilsHelpers.copyAnnotations(from: src, to: dst)
                        }
                    }
                }
                guard outDoc.write(to: outURL) else {
                    try? FileManager.default.removeItem(at: outURL)
                    throw PdfPluginError.writeFailed(outURL.path)
                }
            }
        }
    }

    private static func hasXObjectResources(cgPage: CGPDFPage) -> Bool {
        guard let dict = cgPage.dictionary else { return false }
        var resourcesDict: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dict, "Resources", &resourcesDict),
              let res = resourcesDict
        else { return false }
        var xObjDict: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(res, "XObject", &xObjDict),
           let xObj = xObjDict,
           CGPDFDictionaryGetCount(xObj) > 0 {
            return true
        }
        return false
    }

    private static func hasVectorPaintOperators(cgPage: CGPDFPage) -> Bool {
        guard let table = CGPDFOperatorTableCreate() else { return false }
        defer { CGPDFOperatorTableRelease(table) }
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
