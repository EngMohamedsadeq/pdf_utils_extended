import CoreGraphics
import Foundation
import PDFKit

class PdfLocker {

    func encryptPdf(
        filePath: String,
        ownerPassword: String,
        userPassword: String,
        allowPrinting: Bool,
        allowCopy: Bool
    ) throws -> String {
        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "encrypted_")

        var options: [CFString: Any] = [
            kCGPDFContextOwnerPassword: ownerPassword,
            kCGPDFContextEncryptionKeyLength: 128,
            kCGPDFContextAllowsPrinting: allowPrinting,
            kCGPDFContextAllowsCopying: allowCopy,
        ]
        if !userPassword.isEmpty {
            options[kCGPDFContextUserPassword] = userPassword
        }

        guard let consumer = CGDataConsumer(url: outURL as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: nil, options as CFDictionary)
        else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.pdfContextFailed
        }

        for i in 0..<sourceDoc.pageCount {
            autoreleasepool {
                guard let page = sourceDoc.page(at: i), let cgPage = page.pageRef else { return }
                var mediaBox = page.bounds(for: .mediaBox)
                context.beginPage(mediaBox: &mediaBox)
                context.drawPDFPage(cgPage)
                context.endPage()
            }
        }
        context.closePDF()

        guard FileManager.default.fileExists(atPath: outURL.path) else {
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    func decryptPdf(filePath: String, password: String) throws -> String {
        let doc = try PdfUtilsHelpers.openDocument(path: filePath, password: password)
        let newDoc = PDFDocument()
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i)?.copy() as? PDFPage {
                newDoc.insert(page, at: i)
            }
        }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "decrypted_")
        guard newDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    func getValidityAndProtection(filePath: String, password: String) -> [Bool] {
        guard !filePath.isEmpty, FileManager.default.fileExists(atPath: filePath) else {
            return [false, false, false, false, false]
        }
        let url = URL(fileURLWithPath: filePath)
        guard let doc = PDFDocument(url: url) else {
            return [false, false, false, false, false]
        }

        let isEncrypted = doc.isEncrypted
        if !isEncrypted {
            return [true, false, false, true, true]
        }

        let isOpenProtected = doc.isLocked
        if doc.isLocked {
            if password.isEmpty || !doc.unlock(withPassword: password) {
                return [true, true, true, false, false]
            }
        }

        let canPrint = doc.allowsPrinting
        let canModify = doc.allowsCopying
        return [true, true, isOpenProtected, canPrint, canModify]
    }

    func getPagesSize(filePath: String) throws -> [[Double]] {
        let doc = try PdfUtilsHelpers.openDocument(path: filePath)
        return (0..<doc.pageCount).compactMap { idx in
            guard let page = doc.page(at: idx) else { return nil }
            let size = PdfUtilsHelpers.effectivePageSize(for: page)
            return [Double(idx + 1), Double(size.width), Double(size.height)]
        }
    }
}
