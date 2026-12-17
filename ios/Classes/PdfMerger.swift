import CoreGraphics
import Foundation
import PDFKit
import UIKit

struct PageRotationInfo {
    let pageNumber: Int
    let rotationAngle: Int
}

class PdfMerger {

    func mergePdfs(filesPath: [String]) throws -> String? {
        guard !filesPath.isEmpty else { return nil }

        let mergedPDF = PDFDocument()
        var pageIndex = 0
        for path in filesPath {
            let doc = try PdfUtilsHelpers.openDocument(path: path)
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                mergedPDF.insert(page, at: pageIndex)
                pageIndex += 1
            }
        }

        guard mergedPDF.pageCount > 0 else { return nil }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "merged_")
        guard mergedPDF.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    func splitPdfByPageCount(filePath: String, pageCount: Int) throws -> [String] {
        let doc = try PdfUtilsHelpers.openDocument(path: filePath)
        let total = doc.pageCount
        guard total > 0 else { return [] }

        let safeCount = max(1, pageCount)
        var results: [String] = []
        var createdURLs: [URL] = []

        do {
            var start = 0
            while start < total {
                let end = min(start + safeCount, total)
                let url = try savePageRange(from: doc, startIndex: start, endIndexExclusive: end, prefix: "split_")
                createdURLs.append(url)
                results.append(url.path)
                start = end
            }
            return results
        } catch {
            createdURLs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    func splitPdfByPageNumbers(filePath: String, pageNumbers: [Int]) throws -> [String] {
        let doc = try PdfUtilsHelpers.openDocument(path: filePath)
        let total = doc.pageCount
        guard total > 0 else { return [] }

        let sortedIndices = Array(Set(pageNumbers.filter { $0 >= 1 && $0 <= total })).sorted()
        var results: [String] = []
        var createdURLs: [URL] = []

        do {
            var last = 1
            for idx in sortedIndices {
                if idx > last {
                    let url = try savePageRange(from: doc, startIndex: last - 1, endIndexExclusive: idx - 1, prefix: "segment_")
                    createdURLs.append(url)
                    results.append(url.path)
                }
                last = idx
            }
            if last <= total {
                let url = try savePageRange(from: doc, startIndex: last - 1, endIndexExclusive: total, prefix: "segment_")
                createdURLs.append(url)
                results.append(url.path)
            }
            return results
        } catch {
            createdURLs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    func manipulatePages(
        filePath: String,
        reorder: [Int],
        delete: [Int],
        rotate: [PageRotationInfo]
    ) throws -> String? {
        let doc = try PdfUtilsHelpers.openDocument(path: filePath)
        let total = doc.pageCount
        guard total > 0 else { return nil }

        let deleteSet = Set(delete)
        var rotateMap: [Int: Int] = [:]
        for item in rotate {
            rotateMap[item.pageNumber] = item.rotationAngle
        }

        let sequence = reorder.isEmpty ? Array(1...total) : reorder
        let newDoc = PDFDocument()
        var insertIndex = 0

        for originalIdx in sequence {
            guard originalIdx >= 1 && originalIdx <= total, !deleteSet.contains(originalIdx) else {
                continue
            }
            guard let sourcePage = doc.page(at: originalIdx - 1),
                  let pageCopy = sourcePage.copy() as? PDFPage
            else {
                continue
            }
            if let degrees = rotateMap[originalIdx], degrees != 0 {
                let normalized = ((pageCopy.rotation + degrees) % 360 + 360) % 360
                pageCopy.rotation = normalized
            }
            newDoc.insert(pageCopy, at: insertIndex)
            insertIndex += 1
        }

        guard newDoc.pageCount > 0 else { return nil }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "manipulated_")
        guard newDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    func insertPage(sourcePath: String, insertPath: String, index: Int) throws -> String? {
        let mainDoc = try PdfUtilsHelpers.openDocument(path: sourcePath)
        let insertURL = try PdfUtilsHelpers.requireExistingFile(insertPath)

        let pagesToInsert: [PDFPage]
        if insertPath.lowercased().hasSuffix(".pdf") {
            let insertDoc = try PdfUtilsHelpers.openDocument(path: insertPath)
            pagesToInsert = (0..<insertDoc.pageCount).compactMap { insertDoc.page(at: $0)?.copy() as? PDFPage }
        } else {
            guard let image = UIImage(contentsOfFile: insertURL.path),
                  let page = PDFPage(image: image)
            else {
                throw PdfPluginError.imageDecodeFailed(insertPath)
            }
            pagesToInsert = [page]
        }

        let totalPages = mainDoc.pageCount
        let targetIndex = max(0, min(index, totalPages))
        let finalDoc = PDFDocument()
        var cursor = 0

        for i in 0..<totalPages {
            if i == targetIndex {
                for p in pagesToInsert {
                    finalDoc.insert(p, at: cursor)
                    cursor += 1
                }
            }
            if let existing = mainDoc.page(at: i)?.copy() as? PDFPage {
                finalDoc.insert(existing, at: cursor)
                cursor += 1
            }
        }
        if targetIndex >= totalPages {
            for p in pagesToInsert {
                finalDoc.insert(p, at: cursor)
                cursor += 1
            }
        }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "inserted_")
        guard finalDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    func resizePdf(
        filePath: String,
        targetWidth: CGFloat,
        targetHeight: CGFloat,
        pagesIndex: [Int]?
    ) throws -> String? {
        guard targetWidth > 0, targetHeight > 0 else {
            throw PdfPluginError.invalidArguments("Target width and height must be positive")
        }

        let sourceDoc = try PdfUtilsHelpers.openDocument(path: filePath)
        let resizeSet = pagesIndex.map { Set($0) }
        let resultDoc = PDFDocument()

        for idx in 0..<sourceDoc.pageCount {
            guard let sourcePage = sourceDoc.page(at: idx) else { continue }
            let pageNumber = idx + 1

            if resizeSet == nil || resizeSet!.contains(pageNumber) {
                let resizedPage = try autoreleasepool { () -> PDFPage in
                    guard let cgPage = sourcePage.pageRef else {
                        throw PdfPluginError.pdfContextFailed
                    }
                    let data = NSMutableData()
                    var mediaBox = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
                    guard let consumer = CGDataConsumer(data: data as CFMutableData),
                          let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
                    else {
                        throw PdfPluginError.pdfContextFailed
                    }

                    ctx.beginPDFPage(nil)
                    ctx.setFillColor(UIColor.white.cgColor)
                    ctx.fill(mediaBox)

                    let sourceBox = sourcePage.bounds(for: .cropBox)
                    let effectiveSize = PdfUtilsHelpers.effectivePageSize(for: sourcePage)
                    if effectiveSize.width > 0 && effectiveSize.height > 0 {
                        let scale = min(targetWidth / effectiveSize.width, targetHeight / effectiveSize.height)
                        let scaledW = effectiveSize.width * scale
                        let scaledH = effectiveSize.height * scale
                        let dx = (targetWidth - scaledW) / 2.0
                        let dy = (targetHeight - scaledH) / 2.0

                        ctx.saveGState()
                        let drawRect = CGRect(x: dx, y: dy, width: scaledW, height: scaledH)
                        let transform = cgPage.getDrawingTransform(
                            .cropBox,
                            rect: drawRect,
                            rotate: 0,
                            preserveAspectRatio: true
                        )
                        ctx.concatenate(transform)
                        ctx.clip(to: sourceBox)
                        ctx.drawPDFPage(cgPage)
                        ctx.restoreGState()
                    }

                    ctx.endPDFPage()
                    ctx.closePDF()

                    guard let tempDoc = PDFDocument(data: data as Data),
                          let page = tempDoc.page(at: 0)
                    else {
                        throw PdfPluginError.pdfContextFailed
                    }
                    return page
                }
                resultDoc.insert(resizedPage, at: resultDoc.pageCount)
            } else if let copy = sourcePage.copy() as? PDFPage {
                resultDoc.insert(copy, at: resultDoc.pageCount)
            }
        }

        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "resized_")
        guard resultDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL.path
    }

    private func savePageRange(
        from source: PDFDocument,
        startIndex: Int,
        endIndexExclusive: Int,
        prefix: String
    ) throws -> URL {
        let segmentDoc = PDFDocument()
        var insertAt = 0
        for i in startIndex..<endIndexExclusive {
            if let page = source.page(at: i)?.copy() as? PDFPage {
                segmentDoc.insert(page, at: insertAt)
                insertAt += 1
            }
        }
        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: prefix)
        guard segmentDoc.write(to: outURL) else {
            try? FileManager.default.removeItem(at: outURL)
            throw PdfPluginError.writeFailed(outURL.path)
        }
        return outURL
    }
}
