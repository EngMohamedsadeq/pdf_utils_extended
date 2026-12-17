import Foundation
import PDFKit
import UIKit

enum PdfPluginError: LocalizedError {
    case invalidArguments(String)
    case fileNotFound(String)
    case openDocumentFailed(String)
    case invalidPassword
    case invalidPageRange(String)
    case pdfContextFailed
    case writeFailed(String)
    case imageDecodeFailed(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments(let msg): return msg
        case .fileNotFound(let path): return "File does not exist: \(path)"
        case .openDocumentFailed(let path): return "Unable to open PDF document: \(path)"
        case .invalidPassword: return "Invalid PDF password"
        case .invalidPageRange(let msg): return msg
        case .pdfContextFailed: return "Failed to create PDF graphics context"
        case .writeFailed(let path): return "Failed to write PDF file: \(path)"
        case .imageDecodeFailed(let path): return "Failed to decode image: \(path)"
        case .unsupported(let msg): return msg
        }
    }
}

enum PdfUtilsHelpers {
    static func requireExistingFile(_ path: String) throws -> URL {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) else {
            throw PdfPluginError.fileNotFound(path)
        }
        return URL(fileURLWithPath: trimmed)
    }

    static func createTempPdfURL(prefix: String) -> URL {
        let fileName = "\(prefix)\(UUID().uuidString).pdf"
        return FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    }

    static func openDocument(path: String, password: String = "") throws -> PDFDocument {
        let url = try requireExistingFile(path)
        guard let doc = PDFDocument(url: url) else {
            throw PdfPluginError.openDocumentFailed(path)
        }
        if doc.isLocked {
            if !doc.unlock(withPassword: password) {
                throw PdfPluginError.invalidPassword
            }
        }
        return doc
    }

    static func parseHexColor(_ hex: String, defaultColor: UIColor = .black) -> UIColor {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            return defaultColor
        }
        switch cleaned.count {
        case 6:
            let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x0000FF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        case 8:
            let a = CGFloat((value & 0xFF000000) >> 24) / 255.0
            let r = CGFloat((value & 0x00FF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x0000FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x000000FF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: a)
        default:
            return defaultColor
        }
    }

    static func effectivePageSize(for page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        let rot = ((page.rotation % 360) + 360) % 360
        if rot == 90 || rot == 270 {
            return CGSize(width: box.height, height: box.width)
        }
        return box.size
    }

    static func copyAnnotations(from sourcePage: PDFPage, to targetPage: PDFPage) {
        for annotation in sourcePage.annotations {
            if let copied = annotation.copy() as? PDFAnnotation {
                targetPage.addAnnotation(copied)
            }
        }
    }
}
