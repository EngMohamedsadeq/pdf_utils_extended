import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UIKit

/// Compresses PDF files on iOS while preserving text, fonts, transparency, links,
/// annotations, and document structure — without rasterizing full pages into images.
enum PdfCompressor {
    private static let minImageDimension = 16
    private static let minImageBytesWithoutScale = 2048

    static func compressPdf(
        path: String,
        quality: Int,
        scale: Double,
        unEmbedFonts: Bool
    ) throws -> String {
        if unEmbedFonts {
            throw PdfPluginError.unsupported("unEmbedFonts is not supported natively by PDFKit/CoreGraphics on iOS")
        }

        let sourceURL = try PdfUtilsHelpers.requireExistingFile(path)
        let sourceSize = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.size] as? NSNumber)?.int64Value ?? 0

        let safeQuality = max(1, min(quality, 100))
        let safeScale = max(0.1, min(scale, 1.0))

        guard let sourceDoc = PDFDocument(url: sourceURL) else {
            throw PdfPluginError.openDocumentFailed(path)
        }
        if sourceDoc.isLocked && !sourceDoc.unlock(withPassword: "") {
            throw PdfPluginError.invalidPassword
        }

        let expectedPageCount = sourceDoc.pageCount
        let normalizedURL = PdfUtilsHelpers.createTempPdfURL(prefix: "compress_norm_")
        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "compressed_")
        defer {
            try? FileManager.default.removeItem(at: normalizedURL)
        }

        do {
            // Step 1: Write a clean, canonical PDF via PDFKit (preserves text, fonts, links,
            // annotations, outlines, StructureTreeRoot, and transparency).
            var writeOptions: [PDFDocumentWriteOption: Any] = [:]
            if #available(iOS 16.4, *), safeScale < 1.0 || safeQuality < 90 {
                writeOptions[.optimizeImagesForScreenOption] = true
            }
            guard sourceDoc.write(to: normalizedURL, withOptions: writeOptions) else {
                throw PdfPluginError.writeFailed(normalizedURL.path)
            }

            // Step 2: Stream-recompress opaque JPEG image XObjects using exact xref offsets
            // (covers shared images once per indirect object and images inside Form XObjects)
            // without holding a duplicate copy of the entire PDF in memory.
            let mappedData = try Data(contentsOf: normalizedURL, options: .mappedIfSafe)
            let rewrote = try recompressImageObjectsStreaming(
                from: mappedData,
                to: outURL,
                quality: CGFloat(safeQuality) / 100.0,
                scale: CGFloat(safeScale)
            )

            var validOptimized = false
            if rewrote {
                if let validated = PDFDocument(url: outURL), validated.pageCount == expectedPageCount {
                    validOptimized = true
                } else {
                    try? FileManager.default.removeItem(at: outURL)
                }
            }

            if !validOptimized {
                if FileManager.default.fileExists(atPath: outURL.path) {
                    try? FileManager.default.removeItem(at: outURL)
                }
                try FileManager.default.copyItem(at: normalizedURL, to: outURL)
            }

            // Step 3: Never return a file larger than the original; copy original to isolated temp file.
            let outSize = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            if sourceSize > 0 && outSize >= sourceSize {
                try? FileManager.default.removeItem(at: outURL)
                try FileManager.default.copyItem(at: sourceURL, to: outURL)
            }

            return outURL.path
        } catch {
            try? FileManager.default.removeItem(at: outURL)
            throw error
        }
    }

    // MARK: - XRef-Based Streaming Image XObject Recompression

    private struct XRefEntry {
        let objNumber: Int
        let offset: Int
        let generation: Int
    }

    /// Rewrites indirect objects to `outURL` using exact offsets from the canonical ASCII `xref` table.
    /// Returns `true` if at least one image object was recompressed and written; `false` otherwise.
    private static func recompressImageObjectsStreaming(
        from pdfData: Data,
        to outURL: URL,
        quality: CGFloat,
        scale: CGFloat
    ) throws -> Bool {
        // Locate startxref -> exact xref table offset
        guard let startXrefMarker = pdfData.range(of: Data("startxref".utf8), options: .backwards) else {
            return false
        }
        let afterStartXref = pdfData[startXrefMarker.upperBound..<pdfData.endIndex]
        guard let startXrefStr = String(data: afterStartXref, encoding: .ascii),
              let xrefOffset = startXrefStr
                .components(separatedBy: .whitespacesAndNewlines)
                .first(where: { !$0.isEmpty })
                .flatMap({ Int($0) }),
              xrefOffset > 0,
              xrefOffset < startXrefMarker.lowerBound
        else {
            return false
        }

        // Must be a classic ASCII xref table (not a compressed /XRef stream)
        let xrefHeaderEnd = min(xrefOffset + 4, pdfData.count)
        guard String(data: pdfData[xrefOffset..<xrefHeaderEnd], encoding: .ascii) == "xref" else {
            return false
        }

        guard let trailerRange = pdfData.range(of: Data("trailer".utf8), in: xrefOffset..<startXrefMarker.lowerBound) else {
            return false
        }
        let trailerDictData = pdfData[trailerRange.upperBound..<startXrefMarker.lowerBound]
        if let trailerStr = String(data: trailerDictData, encoding: .isoLatin1),
           trailerStr.contains("/Prev") {
            // Incremental update PDF: avoid rewriting to keep xref chains intact.
            return false
        }

        let entries = parseAsciiXRefTable(in: pdfData, from: xrefOffset, to: trailerRange.lowerBound)
        guard !entries.isEmpty else { return false }

        // Sort entries by byte offset so each object's exact byte slice is [entry.offset, nextOffset).
        let sortedByOffset = entries.sorted { $0.offset < $1.offset }
        guard let firstOffset = sortedByOffset.first?.offset, firstOffset > 0 else {
            return false
        }

        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: outURL)
        defer { try? fileHandle.close() }

        var anyModified = false
        var currentWriteOffset: UInt64 = 0

        func writeChunk(_ chunk: Data) throws {
            if #available(iOS 13.4, *) {
                try fileHandle.write(contentsOf: chunk)
            } else {
                fileHandle.write(chunk)
            }
            currentWriteOffset += UInt64(chunk.count)
        }

        // Write PDF header up to first object
        try writeChunk(pdfData[0..<firstOffset])

        var newOffsets: [Int: (offset: UInt64, gen: Int)] = [:]
        newOffsets.reserveCapacity(sortedByOffset.count)
        var maxObjNumber = 0

        for i in 0..<sortedByOffset.count {
            let entry = sortedByOffset[i]
            if entry.objNumber > maxObjNumber {
                maxObjNumber = entry.objNumber
            }

            let sliceEnd = (i + 1 < sortedByOffset.count) ? sortedByOffset[i + 1].offset : xrefOffset
            guard entry.offset >= 0, sliceEnd > entry.offset, sliceEnd <= xrefOffset else {
                try? FileManager.default.removeItem(at: outURL)
                return false
            }

            newOffsets[entry.objNumber] = (currentWriteOffset, entry.generation)

            let objectBytes: Data = autoreleasepool {
                let rawSlice = pdfData[entry.offset..<sliceEnd]
                if let replaced = tryRecompressSingleImageObject(
                    objectData: rawSlice,
                    objNumber: entry.objNumber,
                    generation: entry.generation,
                    quality: quality,
                    scale: scale
                ) {
                    anyModified = true
                    return replaced
                }
                return Data(rawSlice)
            }

            try writeChunk(objectBytes)
            if objectBytes.last != 0x0A {
                try writeChunk(Data([0x0A]))
            }
        }

        if !anyModified {
            try? fileHandle.close()
            try? FileManager.default.removeItem(at: outURL)
            return false
        }

        // Write rebuilt ASCII xref table
        let newXrefOffset = currentWriteOffset
        var xrefString = "xref\n0 \(maxObjNumber + 1)\n"
        xrefString += "0000000000 65535 f \n"
        for num in 1...maxObjNumber {
            if let entry = newOffsets[num] {
                xrefString += String(format: "%010llu %05d n \n", entry.offset, entry.gen)
            } else {
                xrefString += "0000000000 65535 f \n"
            }
        }

        try writeChunk(Data(xrefString.utf8))
        try writeChunk(Data("trailer".utf8))
        try writeChunk(trailerDictData)
        try writeChunk(Data("startxref\n\(newXrefOffset)\n%%EOF\n".utf8))
        return true
    }

    private static func parseAsciiXRefTable(in data: Data, from start: Int, to end: Int) -> [XRefEntry] {
        guard let tableText = String(data: data[start..<end], encoding: .ascii) else {
            return []
        }
        let lines = tableText.components(separatedBy: .newlines)
        var entries: [XRefEntry] = []
        var lineIndex = 0

        // Skip leading "xref" line
        while lineIndex < lines.count {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespaces)
            lineIndex += 1
            if trimmed == "xref" { break }
        }

        while lineIndex < lines.count {
            let header = lines[lineIndex].trimmingCharacters(in: .whitespaces)
            lineIndex += 1
            if header.isEmpty { continue }

            let headerParts = header.split(separator: " ")
            guard headerParts.count == 2,
                  let startObj = Int(headerParts[0]),
                  let count = Int(headerParts[1]),
                  count >= 0
            else {
                break
            }

            for offsetInSection in 0..<count {
                guard lineIndex < lines.count else { return [] }
                let entryLine = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                lineIndex += 1
                let parts = entryLine.split(separator: " ")
                guard parts.count >= 3,
                      let byteOffset = Int(parts[0]),
                      let gen = Int(parts[1])
                else {
                    continue
                }
                let flag = parts[2]
                let objNum = startObj + offsetInSection
                if flag == "n" && objNum > 0 && byteOffset > 0 {
                    entries.append(XRefEntry(objNumber: objNum, offset: byteOffset, generation: gen))
                }
            }
        }

        return entries
    }

    private static func tryRecompressSingleImageObject(
        objectData: Data,
        objNumber: Int,
        generation: Int,
        quality: CGFloat,
        scale: CGFloat
    ) -> Data? {
        let streamKeyword = Data("stream".utf8)
        let endStreamKeyword = Data("endstream".utf8)

        guard let streamRange = objectData.range(of: streamKeyword),
              let endStreamRange = objectData.range(of: endStreamKeyword, options: .backwards),
              endStreamRange.lowerBound > streamRange.upperBound
        else {
            return nil
        }

        let dictSlice = objectData[objectData.startIndex..<streamRange.lowerBound]
        guard let dictString = String(data: dictSlice, encoding: .isoLatin1) else {
            return nil
        }

        // Only target opaque JPEG (/DCTDecode) image XObjects; leave masks, SMask,
        // 1-bit scans, layers (/OC), CMYK/Indexed/ICCBased, and FlateDecode images intact.
        guard dictString.contains("/Subtype /Image") || dictString.contains("/Subtype/Image") else {
            return nil
        }
        guard dictString.contains("/DCTDecode") else {
            return nil
        }
        if dictString.contains("/SMask") ||
            dictString.contains("/Mask") ||
            dictString.contains("/ImageMask true") ||
            dictString.contains("/Decode ") ||
            dictString.contains("/Decode[") ||
            dictString.contains("/OC ") ||
            dictString.contains("/OC/") ||
            dictString.contains("/DeviceCMYK") ||
            dictString.contains("/Indexed") ||
            dictString.contains("/ICCBased") {
            return nil
        }

        guard let origWidth = extractIntValue(forKey: "/Width", in: dictString),
              let origHeight = extractIntValue(forKey: "/Height", in: dictString),
              origWidth >= minImageDimension,
              origHeight >= minImageDimension
        else {
            return nil
        }

        // Advance past EOL after "stream" (\r\n or \n)
        var dataStart = streamRange.upperBound
        if dataStart < endStreamRange.lowerBound && objectData[dataStart] == 0x0D {
            dataStart += 1
        }
        if dataStart < endStreamRange.lowerBound && objectData[dataStart] == 0x0A {
            dataStart += 1
        }

        var dataEnd = endStreamRange.lowerBound
        while dataEnd > dataStart && (objectData[dataEnd - 1] == 0x0A || objectData[dataEnd - 1] == 0x0D) {
            dataEnd -= 1
        }

        let originalStreamLength = dataEnd - dataStart
        guard originalStreamLength > 0 else { return nil }
        if scale >= 1.0 && originalStreamLength < minImageBytesWithoutScale {
            return nil
        }

        let jpegData = objectData[dataStart..<dataEnd]
        let targetWidth = max(1, Int((CGFloat(origWidth) * scale).rounded()))
        let targetHeight = max(1, Int((CGFloat(origHeight) * scale).rounded()))

        guard let imageSource = CGImageSourceCreateWithData(jpegData as CFData, nil) else {
            return nil
        }

        let cgImage: CGImage?
        if scale < 1.0 {
            let maxPixel = max(targetWidth, targetHeight)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: false,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary)
        } else {
            let options: [CFString: Any] = [
                kCGImageSourceShouldCacheImmediately: false,
            ]
            cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, options as CFDictionary)
        }

        guard let finalCGImage = cgImage else { return nil }
        let uiImage = UIImage(cgImage: finalCGImage)
        guard let recompressed = uiImage.jpegData(compressionQuality: quality) else {
            return nil
        }

        // Never replace an image with a larger compressed version.
        guard recompressed.count < originalStreamLength else {
            return nil
        }

        // UIImage.jpegData always produces a 3-channel YCbCr/RGB JPEG, so /ColorSpace MUST be /DeviceRGB.
        let interpolate = dictString.contains("/Interpolate true") ? " /Interpolate true" : ""
        let structParent = extractIntValue(forKey: "/StructParent", in: dictString)
            .map { " /StructParent \($0)" } ?? ""

        let header = "\(objNumber) \(generation) obj\n" +
            "<< /Type /XObject /Subtype /Image /Width \(finalCGImage.width) /Height \(finalCGImage.height) " +
            "/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode\(interpolate)\(structParent) " +
            "/Length \(recompressed.count) >>\nstream\n"
        let footer = "\nendstream\nendobj\n"

        var newObj = Data()
        newObj.reserveCapacity(header.utf8.count + recompressed.count + footer.utf8.count)
        newObj.append(Data(header.utf8))
        newObj.append(recompressed)
        newObj.append(Data(footer.utf8))
        return newObj
    }

    private static func extractIntValue(forKey key: String, in dict: String) -> Int? {
        guard let range = dict.range(of: key) else { return nil }
        let suffix = dict[range.upperBound...].trimmingCharacters(in: .whitespaces)
        var digits = ""
        for ch in suffix {
            if ch.isNumber {
                digits.append(ch)
            } else {
                break
            }
        }
        return Int(digits)
    }
}
