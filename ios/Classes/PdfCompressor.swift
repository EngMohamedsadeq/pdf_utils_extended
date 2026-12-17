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

        let normalizedURL = PdfUtilsHelpers.createTempPdfURL(prefix: "compress_norm_")
        let outURL = PdfUtilsHelpers.createTempPdfURL(prefix: "compressed_")
        defer {
            try? FileManager.default.removeItem(at: normalizedURL)
        }

        // Step 1: Write a clean, canonical PDF via PDFKit (preserves text, fonts, links,
        // annotations, outlines, StructureTreeRoot, and transparency).
        var writeOptions: [PDFDocumentWriteOption: Any] = [:]
        if #available(iOS 16.4, *), safeScale < 1.0 || safeQuality < 90 {
            writeOptions[.optimizeImagesForScreenOption] = true
        }
        guard sourceDoc.write(to: normalizedURL, withOptions: writeOptions) else {
            throw PdfPluginError.writeFailed(normalizedURL.path)
        }

        // Step 2: Recompress embedded opaque JPEG image XObjects in-place inside the canonical PDF
        // (covers shared images once per indirect object and images inside Form XObjects).
        let normalizedData = try Data(contentsOf: normalizedURL, options: .mappedIfSafe)
        let optimizedData = recompressImageObjects(
            in: normalizedData,
            quality: CGFloat(safeQuality) / 100.0,
            scale: CGFloat(safeScale)
        )

        var wroteOptimized = false
        if let optimizedData = optimizedData {
            try optimizedData.write(to: outURL, options: .atomic)
            if let validated = PDFDocument(url: outURL), validated.pageCount == sourceDoc.pageCount {
                wroteOptimized = true
            } else {
                try? FileManager.default.removeItem(at: outURL)
            }
        }

        if !wroteOptimized {
            try FileManager.default.copyItem(at: normalizedURL, to: outURL)
        }

        // Step 3: Never return a file larger than the original; copy original to isolated temp file.
        let outSize = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        if sourceSize > 0 && outSize >= sourceSize {
            try? FileManager.default.removeItem(at: outURL)
            try FileManager.default.copyItem(at: sourceURL, to: outURL)
        }

        return outURL.path
    }

    // MARK: - Canonical PDF Image XObject Stream Recompression

    private struct IndirectObjectRange {
        let objNumber: Int
        let generation: Int
        let headerStart: Int
        let bodyStart: Int
        let endObjEnd: Int
    }

    private static func recompressImageObjects(
        in pdfData: Data,
        quality: CGFloat,
        scale: CGFloat
    ) -> Data? {
        // Locate classic ASCII xref table & trailer written by PDFKit.
        guard let xrefRange = pdfData.range(of: Data("xref".utf8), options: .backwards),
              let trailerRange = pdfData.range(of: Data("trailer".utf8), options: .backwards),
              trailerRange.lowerBound > xrefRange.lowerBound,
              let startXrefRange = pdfData.range(of: Data("startxref".utf8), options: .backwards),
              startXrefRange.lowerBound > trailerRange.lowerBound
        else {
            return nil
        }

        let trailerDictData = pdfData[trailerRange.upperBound..<startXrefRange.lowerBound]
        let objects = parseIndirectObjects(in: pdfData, limit: xrefRange.lowerBound)
        guard !objects.isEmpty else { return nil }

        var anyModified = false
        var output = Data()
        output.reserveCapacity(pdfData.count)

        // Copy PDF header up to first object
        let firstObjStart = objects[0].headerStart
        output.append(pdfData[0..<firstObjStart])

        var newOffsets: [Int: (offset: Int, gen: Int)] = [:]
        var maxObjNumber = 0

        for obj in objects {
            if obj.objNumber > maxObjNumber {
                maxObjNumber = obj.objNumber
            }
            newOffsets[obj.objNumber] = (output.count, obj.generation)

            let objSlice = pdfData[obj.headerStart..<obj.endObjEnd]
            if let replaced = tryRecompressSingleImageObject(
                objectData: objSlice,
                objNumber: obj.objNumber,
                generation: obj.generation,
                quality: quality,
                scale: scale
            ) {
                output.append(replaced)
                anyModified = true
            } else {
                output.append(objSlice)
            }
            if output.last != 0x0A {
                output.append(0x0A)
            }
        }

        guard anyModified else { return nil }

        // Rebuild clean ASCII xref table
        let newXrefOffset = output.count
        var xrefString = "xref\n0 \(maxObjNumber + 1)\n"
        xrefString += "0000000000 65535 f \n"
        for num in 1...maxObjNumber {
            if let entry = newOffsets[num] {
                xrefString += String(format: "%010d %05d n \n", entry.offset, entry.gen)
            } else {
                xrefString += "0000000000 65535 f \n"
            }
        }

        output.append(Data(xrefString.utf8))
        output.append(Data("trailer".utf8))
        output.append(trailerDictData)
        output.append(Data("startxref\n\(newXrefOffset)\n%%EOF\n".utf8))
        return output
    }

    private static func parseIndirectObjects(in data: Data, limit: Int) -> [IndirectObjectRange] {
        let objMarker = Data(" obj".utf8)
        let endObjMarker = Data("endobj".utf8)
        var results: [IndirectObjectRange] = []
        var cursor = 0

        while cursor < limit {
            guard let endObjRange = data.range(of: endObjMarker, in: cursor..<limit) else {
                break
            }

            // Find matching "N G obj" near cursor
            var searchPos = cursor
            var foundHeader: (Int, Int, Int, Int)? = nil
            while searchPos < endObjRange.lowerBound {
                guard let markerRange = data.range(of: objMarker, in: searchPos..<endObjRange.lowerBound) else {
                    break
                }
                // Check line start before markerRange
                var lineStart = markerRange.lowerBound
                while lineStart > cursor && data[lineStart - 1] != 0x0A && data[lineStart - 1] != 0x0D {
                    lineStart -= 1
                }
                if let headerStr = String(data: data[lineStart..<markerRange.lowerBound], encoding: .ascii) {
                    let parts = headerStr.trimmingCharacters(in: .whitespaces).split(separator: " ")
                    if parts.count == 2, let num = Int(parts[0]), let gen = Int(parts[1]), num > 0 {
                        foundHeader = (num, gen, lineStart, markerRange.upperBound)
                        break
                    }
                }
                searchPos = markerRange.upperBound
            }

            if let header = foundHeader {
                results.append(IndirectObjectRange(
                    objNumber: header.0,
                    generation: header.1,
                    headerStart: header.2,
                    bodyStart: header.3,
                    endObjEnd: endObjRange.upperBound
                ))
            }
            cursor = endObjRange.upperBound
        }

        return results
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
        // 1-bit scans, CMYK/Indexed/ICCBased, and FlateDecode transparent images intact.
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

        return autoreleasepool {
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
                cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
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

            let isGray = dictString.contains("/DeviceGray")
            let colorSpace = isGray ? "/DeviceGray" : "/DeviceRGB"
            let interpolate = dictString.contains("/Interpolate true") ? " /Interpolate true" : ""

            let header = "\(objNumber) \(generation) obj\n" +
                "<< /Type /XObject /Subtype /Image /Width \(finalCGImage.width) /Height \(finalCGImage.height) " +
                "/ColorSpace \(colorSpace) /BitsPerComponent 8 /Filter /DCTDecode\(interpolate) " +
                "/Length \(recompressed.count) >>\nstream\n"
            let footer = "\nendstream\nendobj"

            var newObj = Data()
            newObj.reserveCapacity(header.utf8.count + recompressed.count + footer.utf8.count)
            newObj.append(Data(header.utf8))
            newObj.append(recompressed)
            newObj.append(Data(footer.utf8))
            return newObj
        }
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
