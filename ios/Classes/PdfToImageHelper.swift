import CoreGraphics
import Foundation
import PDFKit
import UIKit

enum ImageFormat: String {
    case png
    case jpg

    var fileExtension: String { rawValue }
}

struct PdfToImagesConfig {
    let pagesIndex: [Int]?
    let imgFormat: ImageFormat
    let quality: Int
    let scale: CGFloat

    init(
        pagesIndex: [Int]? = nil,
        imgFormat: ImageFormat = .png,
        quality: Int = 100,
        scale: CGFloat = 3.0
    ) {
        self.pagesIndex = pagesIndex
        self.imgFormat = imgFormat
        self.quality = max(1, min(quality, 100))
        self.scale = max(0.05, scale)
    }

    init(from dict: [String: Any]?) {
        guard let dict = dict else {
            self = PdfToImagesConfig()
            return
        }

        let rawPages = dict["pagesIndex"] as? [Any]
        let parsedPages = rawPages?.compactMap { ($0 as? NSNumber)?.intValue }
        let formatRaw = (dict["imgFormat"] as? String)?.lowercased()
        let format = formatRaw.flatMap { ImageFormat(rawValue: $0) } ?? .png
        let quality = (dict["quality"] as? NSNumber)?.intValue ?? 100
        let scale = (dict["scale"] as? NSNumber)?.doubleValue ?? 3.0

        self = PdfToImagesConfig(
            pagesIndex: parsedPages?.isEmpty == true ? nil : parsedPages,
            imgFormat: format,
            quality: quality,
            scale: CGFloat(scale)
        )
    }

    var normalizedQuality: CGFloat { CGFloat(quality) / 100.0 }
}

class PdfToImageHelper {
    private static let maxLongImagePixels: Double = 40_000_000.0
    private static let maxLongImageDimension: CGFloat = 16_384.0

    static func pdfToImages(
        inputPath: String,
        outputDirectory: String,
        config: PdfToImagesConfig?
    ) throws -> [String] {
        let pdfDocument = try PdfUtilsHelpers.openDocument(path: inputPath)
        let resolvedConfig = config ?? PdfToImagesConfig()

        let outputURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        if !FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        }

        let targetPages = resolvedConfig.pagesIndex ?? Array(0..<pdfDocument.pageCount)
        guard targetPages.allSatisfy({ $0 >= 0 && $0 < pdfDocument.pageCount }) else {
            throw PdfPluginError.invalidPageRange("pageNumbers is invalid")
        }

        var imagesPath: [String] = []
        imagesPath.reserveCapacity(targetPages.count)
        var createdURLs: [URL] = []
        createdURLs.reserveCapacity(targetPages.count)

        do {
            for index in targetPages {
                try autoreleasepool {
                    guard let pdfPage = pdfDocument.page(at: index) else {
                        throw PdfPluginError.invalidPageRange("Invalid page index: \(index)")
                    }

                    let pageSize = PdfUtilsHelpers.effectivePageSize(for: pdfPage)
                    let renderSize = CGSize(
                        width: max(1.0, (pageSize.width * resolvedConfig.scale).rounded()),
                        height: max(1.0, (pageSize.height * resolvedConfig.scale).rounded())
                    )

                    let rendererFormat = UIGraphicsImageRendererFormat()
                    rendererFormat.scale = 1.0
                    rendererFormat.opaque = true
                    rendererFormat.preferredRange = .standard
                    let renderer = UIGraphicsImageRenderer(size: renderSize, format: rendererFormat)

                    let drawActions: (UIGraphicsImageRendererContext) -> Void = { context in
                        let cgContext = context.cgContext
                        cgContext.setFillColor(UIColor.white.cgColor)
                        cgContext.fill(CGRect(origin: .zero, size: renderSize))

                        cgContext.translateBy(x: 0.0, y: renderSize.height)
                        cgContext.scaleBy(x: resolvedConfig.scale, y: -resolvedConfig.scale)
                        pdfPage.draw(with: .cropBox, to: cgContext)
                    }

                    let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                    let fileName = "split_page_\(timestamp)_\(index + 1).\(resolvedConfig.imgFormat.fileExtension)"
                    let fileURL = outputURL.appendingPathComponent(fileName)

                    let imageData: Data
                    switch resolvedConfig.imgFormat {
                    case .png:
                        imageData = renderer.pngData(actions: drawActions)
                    case .jpg:
                        imageData = renderer.jpegData(
                            withCompressionQuality: resolvedConfig.normalizedQuality,
                            actions: drawActions
                        )
                    }

                    try imageData.write(to: fileURL, options: .atomic)
                    createdURLs.append(fileURL)
                    imagesPath.append(fileURL.path)
                }
            }
            return imagesPath
        } catch {
            createdURLs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    static func pdfToLongImage(
        inputPath: String,
        outputPath: String,
        config: PdfToImagesConfig?
    ) throws -> String {
        let pdfDocument = try PdfUtilsHelpers.openDocument(path: inputPath)
        let resolvedConfig = config ?? PdfToImagesConfig()

        let targetPages = resolvedConfig.pagesIndex ?? Array(0..<pdfDocument.pageCount)
        guard !targetPages.isEmpty,
              targetPages.allSatisfy({ $0 >= 0 && $0 < pdfDocument.pageCount })
        else {
            throw PdfPluginError.invalidPageRange("pageNumbers is invalid")
        }

        var baseSizes: [CGSize] = []
        baseSizes.reserveCapacity(targetPages.count)
        var rawMaxWidth: CGFloat = 0
        var rawTotalHeight: CGFloat = 0

        for index in targetPages {
            guard let pdfPage = pdfDocument.page(at: index) else {
                throw PdfPluginError.invalidPageRange("Invalid page index: \(index)")
            }
            let pageSize = PdfUtilsHelpers.effectivePageSize(for: pdfPage)
            baseSizes.append(pageSize)
            rawMaxWidth = max(rawMaxWidth, pageSize.width)
            rawTotalHeight += pageSize.height
        }

        guard rawMaxWidth > 0, rawTotalHeight > 0 else {
            throw PdfPluginError.invalidArguments("Resulting image size is invalid")
        }

        // Compute safe effective scale so very large multi-page PDFs do not exceed iOS memory limits.
        var effectiveScale = resolvedConfig.scale
        let scaledMaxWidth = rawMaxWidth * effectiveScale
        let scaledTotalHeight = rawTotalHeight * effectiveScale
        if scaledMaxWidth > maxLongImageDimension {
            effectiveScale = min(effectiveScale, maxLongImageDimension / rawMaxWidth)
        }
        if scaledTotalHeight > maxLongImageDimension {
            effectiveScale = min(effectiveScale, maxLongImageDimension / rawTotalHeight)
        }
        let estimatedPixels = Double(rawMaxWidth * effectiveScale) * Double(rawTotalHeight * effectiveScale)
        if estimatedPixels > maxLongImagePixels {
            effectiveScale *= CGFloat((maxLongImagePixels / estimatedPixels).squareRoot())
        }
        effectiveScale = max(0.05, effectiveScale)

        var pageSizes: [CGSize] = []
        pageSizes.reserveCapacity(baseSizes.count)
        var maxWidth: CGFloat = 0
        var totalHeight: CGFloat = 0
        for size in baseSizes {
            let renderSize = CGSize(
                width: max(1.0, (size.width * effectiveScale).rounded()),
                height: max(1.0, (size.height * effectiveScale).rounded())
            )
            pageSizes.append(renderSize)
            maxWidth = max(maxWidth, renderSize.width)
            totalHeight += renderSize.height
        }

        let finalSize = CGSize(width: maxWidth, height: totalHeight)
        let outputURL = URL(fileURLWithPath: outputPath)
        let parentDir = outputURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parentDir.path) {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        try autoreleasepool {
            let rendererFormat = UIGraphicsImageRendererFormat()
            rendererFormat.scale = 1.0
            rendererFormat.opaque = true
            rendererFormat.preferredRange = .standard
            let renderer = UIGraphicsImageRenderer(size: finalSize, format: rendererFormat)

            let drawActions: (UIGraphicsImageRendererContext) -> Void = { context in
                let cgContext = context.cgContext
                cgContext.setFillColor(UIColor.white.cgColor)
                cgContext.fill(CGRect(origin: .zero, size: finalSize))

                var currentY: CGFloat = 0
                for (i, pageIndex) in targetPages.enumerated() {
                    autoreleasepool {
                        guard let pdfPage = pdfDocument.page(at: pageIndex) else { return }
                        let size = pageSizes[i]
                        cgContext.saveGState()
                        cgContext.translateBy(x: 0.0, y: currentY + size.height)
                        cgContext.scaleBy(x: effectiveScale, y: -effectiveScale)
                        pdfPage.draw(with: .cropBox, to: cgContext)
                        cgContext.restoreGState()
                        currentY += size.height
                    }
                }
            }

            let imageData: Data
            switch resolvedConfig.imgFormat {
            case .png:
                imageData = renderer.pngData(actions: drawActions)
            case .jpg:
                imageData = renderer.jpegData(
                    withCompressionQuality: resolvedConfig.normalizedQuality,
                    actions: drawActions
                )
            }

            try imageData.write(to: outputURL, options: .atomic)
        }

        return outputURL.path
    }
}
