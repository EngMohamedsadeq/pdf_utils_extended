import Foundation
import PDFKit
import UIKit

class ImagesToPdfHelper {

    static func imagesToPdfs(imagesPath: [String], createSingle: Bool) throws -> [String] {
        guard !imagesPath.isEmpty else { return [] }

        let imageURLs = try imagesPath.map { try PdfUtilsHelpers.requireExistingFile($0) }

        if createSingle {
            let pdfDocument = PDFDocument()
            for url in imageURLs {
                try autoreleasepool {
                    guard let image = UIImage(contentsOfFile: url.path),
                          let pdfPage = PDFPage(image: image)
                    else {
                        throw PdfPluginError.imageDecodeFailed(url.path)
                    }
                    pdfDocument.insert(pdfPage, at: pdfDocument.pageCount)
                }
            }
            let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "converted_")
            guard pdfDocument.write(to: outURL) else {
                try? FileManager.default.removeItem(at: outURL)
                throw PdfPluginError.writeFailed(outURL.path)
            }
            return [outURL.path]
        } else {
            var createdURLs: [URL] = []
            do {
                return try imageURLs.map { url in
                    try autoreleasepool {
                        guard let image = UIImage(contentsOfFile: url.path),
                              let pdfPage = PDFPage(image: image)
                        else {
                            throw PdfPluginError.imageDecodeFailed(url.path)
                        }
                        let doc = PDFDocument()
                        doc.insert(pdfPage, at: 0)
                        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "converted_")
                        createdURLs.append(outURL)
                        guard doc.write(to: outURL) else {
                            throw PdfPluginError.writeFailed(outURL.path)
                        }
                        return outURL.path
                    }
                }
            } catch {
                createdURLs.forEach { try? FileManager.default.removeItem(at: $0) }
                throw error
            }
        }
    }
}
