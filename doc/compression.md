# PDF Compression

`pdf_utils_extended` compresses PDF files by optimizing embedded images **in-place** without rasterizing pages into bitmaps. Selectable text, fonts, links, annotations, page dimensions, image transparency, and `StructureTreeRoot` are preserved, and the original file is never modified.

![PDF Compression](screenshots/compress.png)
*Figure: Compressing PDFs to reduce file size.*

## Usage

```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

Future<void> compress() async {
  final compressedFile = await PdfUtils.compressPdf(
    filePath: '/path/to/large_doc.pdf',
    quality: 60,          // JPEG quality: 1–100 (default: 80)
    scale: 0.7,           // Image scale factor: 0.1–1.0 (default: 1.0)
    unEmbedFonts: false,  // Android-only: safely un-embeds Standard 14 simple fonts
  );

  if (compressedFile != null) {
    print('Compressed PDF saved at: ${compressedFile.path}');
  }
}
```

## Parameters

| Parameter | Type | Default | Range | Description |
| :--- | :--- | :---: | :---: | :--- |
| `filePath` | `String` | required | — | Path to the source PDF file (never modified). |
| `quality` | `int` | `80` | `1..100` | JPEG compression quality for opaque internal images. |
| `scale` | `double` | `1.0` | `0.1..1.0` | Downscaling factor applied to internal images (`1.0` keeps original resolution). |
| `unEmbedFonts` | `bool` | `false` | `true`/`false` | **Android only.** Safely strips embedded font streams from non-subsetted PDF Standard 14 simple fonts (leaves custom, subsetted, and Unicode/CID fonts untouched). Throws `UnsupportedError` on iOS. |

## Recommended Presets

| Level | `quality` | `scale` | Typical Use Case |
| :--- | :---: | :---: | :--- |
| **High Quality** | `80` | `1.0` | Archiving & print-ready documents |
| **Balanced** | `60` | `0.7` | Sharing, email & mobile uploads |
| **Compact** | `40` | `0.5` | Maximum size reduction for scanned PDFs |

## Guarantees & Platform Notes

- **Shared images & Form XObjects**: Shared images are compressed once and reused across pages; images nested inside `Form XObjects` are also optimized.
- **Transparency & 1-bit scans**: Images with alpha/masks (`/SMask`, `/Mask`, `/ImageMask`) and 1-bit monochrome scans are preserved without turning transparent areas black.
- **No size inflation**: Neither individual images nor the final output PDF are replaced with larger versions.
- **iOS notes**: On iOS 16.4+, `PDFDocumentWriteOption.optimizeImagesForScreenOption` is leveraged alongside direct xref-based `/DCTDecode` image stream recompression. On iOS 13.0–16.3, direct stream recompression optimizes opaque JPEG image streams while keeping non-JPEG/transparent images intact.
