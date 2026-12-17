# pdf_utils_extended

A comprehensive, standalone Flutter plugin for native PDF manipulation, optimization, viewing, and invoice generation on **Android** (PDFBox + PdfRenderer) and **iOS** (PDFKit + CoreGraphics + CoreText + ImageIO) — with full **AGP 9 & Built-in Kotlin** support.

[![pub package](https://img.shields.io/pub/v/pdf_utils_extended.svg)](https://pub.dev/packages/pdf_utils_extended)
[![Dart](https://img.shields.io/badge/language-Dart-blue.svg)](https://dart.dev)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

[**Pub.dev**](https://pub.dev/packages/pdf_utils_extended) | [**Repository**](https://github.com/EngMohamedsadeq/pdf_utils_extended) | [**Issues**](https://github.com/EngMohamedsadeq/pdf_utils_extended/issues) | [**Documentation**](doc/compression.md)

---

## Requirements & Compatibility

| Requirement | Minimum / Target | Notes |
| :--- | :--- | :--- |
| **Dart SDK** | `^3.12.0` | Required by latest dependencies (`pdf ^3.13.1`) |
| **Flutter SDK** | `>=3.44.0` | Required for native Built-in Kotlin & `kotlin.compilerOptions` |
| **Android** | `minSdk 24`, `compileSdk 36` | Native **AGP 9.x & Built-in Kotlin** (no `android.builtInKotlin=false` workaround needed); uses `kotlin.compilerOptions` (`JVM_17`), Gradle `9.x`, JDK `17` |
| **iOS** | `iOS 13.0+` | Swift `5.0`, native `PDFKit`, `CoreGraphics`, `CoreText`, `ImageIO` (no third-party CocoaPods) |

---

## Platform Support Matrix (Android & iOS)

| Feature | Method | Android | iOS | Platform Notes / Limitations |
| :--- | :--- | :---: | :---: | :--- |
| **PDF Compression** | `PdfUtils.compressPdf` | ✅ | ✅ | Non-rasterizing on both platforms (preserves text, fonts, transparency, links & `StructureTreeRoot`). `unEmbedFonts: true` is **Android-only** (throws `UnsupportedError` on iOS). On iOS < 16.4, direct stream recompression targets opaque JPEG (`/DCTDecode`) images; iOS 16.4+ also leverages `optimizeImagesForScreenOption`. |
| **Merge PDFs** | `PdfUtils.mergePdfs` | ✅ | ✅ | High-speed native merge without modifying source files |
| **Split by Page Count** | `PdfUtils.splitPdfByPageCount` | ✅ | ✅ | Splits into fixed-size PDF chunks |
| **Split by Page Numbers** | `PdfUtils.splitPdfByPageNumbers` | ✅ | ✅ | Splits at 1-based page indices |
| **Reorder / Delete / Rotate** | `PdfUtils.manipulatePages` | ✅ | ✅ | Single-pass native page manipulation |
| **Insert Page (PDF / Image)** | `PdfUtils.addPage` | ✅ | ✅ | Supports 0-based `index` or 1-based `beforePage` / `afterPage` |
| **Resize / Scale Pages** | `PdfUtils.resizePdf` | ✅ | ✅ | Vector-preserving aspect-ratio scaling & centering |
| **Blank Page Removal** | `PdfUtils.removeBlankPages` | ✅ | ✅ | Detects text, images/forms, annotations & vector drawings |
| **Watermarking** | `PdfUtils.addWatermark` | ✅ | ✅ | Text, inline `{image}`, opacity, background & 10 placements |
| **Page Numbering / Headers** | `PdfUtils.addPageNumbers` | ✅ | ✅ | Dynamic `{n}`, `{total}`, `{image}` tags & 6 placements |
| **Encrypt PDF** | `PdfUtils.encryptPdf` | ✅ | ✅ | **Android**: full granular permissions + AES-128. **iOS**: `allowPrinting` & `allowCopy` + 128-bit encryption (CoreGraphics limitation) |
| **Decrypt PDF** | `PdfUtils.decryptPdf` | ✅ | ✅ | Writes decrypted copy to a new temp file (never mutates original) |
| **Validity & Protection** | `PdfUtils.getValidity` | ✅ | ✅ | Distinguishes valid/corrupt, owner vs. open password & permissions |
| **Page Dimensions** | `PdfUtils.getPagesSize` | ✅ | ✅ | Rotation-aware visible dimensions (`cropBox`) |
| **Text & Metadata Extraction** | `PDFDoc` / `getFullText` / `getPageText` / `getDocInfo` / `getPageCount` | ✅ | ✅ | Native PDFBox (Android) & PDFKit (iOS) |
| **Images to PDF** | `PdfUtils.imagesToPdfs` | ✅ | ✅ | Single combined PDF or one PDF per image |
| **PDF to Images** | `PdfUtils.pdfToImages` | ✅ | ✅ | Supports `scale`, `quality`, `imgFormat` (`jpg`/`png`) & `pagesIndex` |
| **PDF to Long Image** | `PdfUtils.pdfToLongImage` | ✅ | ✅ | Memory-bounded vertical stitching with automatic scale safety cap |
| **Lightweight Thumbnails** | `PdfUtils.getPdfThumbnails` | ✅ | ✅ | Fast page previews stored in app temp directory |
| **Native System Printing** | `PdfUtils.printPdf` | ✅ | ✅ | Android `PrintManager` & iOS `UIPrintInteractionController` |
| **Advanced PDF Viewer** | `BipPdfViewer` / `PdfReader` | ✅ | ✅ | Pinch zoom, floating controls, cached thumbnails & print button |
| **Invoice Generation** | `PdfInvoiceGenerator.generate` | ✅ | ✅ | Pure Dart multi-page invoice PDF with QR code & per-item VAT |

---

## Installation

Add `pdf_utils_extended` to your `pubspec.yaml`:

```yaml
dependencies:
  pdf_utils_extended: ^3.3.0
```

---

## PDF Compression Guide

`PdfUtils.compressPdf` optimizes embedded images **in-place** without rasterizing pages, preserving selectable text, fonts, links, annotations, image transparency, and `StructureTreeRoot`. Original files are never modified, and neither individual images nor the final PDF are replaced with larger versions.

```dart
final File? compressed = await PdfUtils.compressPdf(
  filePath: '/path/to/large.pdf',
  quality: 60,        // JPEG quality: 1–100 (default: 80)
  scale: 0.7,         // Image downscale factor: 0.1–1.0 (default: 1.0)
  unEmbedFonts: false, // Android-only: safely un-embeds Standard 14 simple fonts (default: false)
);
```

### Recommended Presets

| Preset | `quality` | `scale` | Best For |
| :--- | :---: | :---: | :--- |
| **High Quality** | `80` | `1.0` | Archival documents & crisp graphics |
| **Balanced (Recommended)** | `60` | `0.7` | General sharing, email & mobile uploads |
| **Compact / Screen** | `40` | `0.5` | Maximum size reduction for heavy scanned PDFs |

See **[doc/compression.md](doc/compression.md)** for full details.

---

## Quick Start

### 1. Merging & Splitting PDFs
```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

final File? merged = await PdfUtils.mergePdfs(['path1.pdf', 'path2.pdf']);
final List<File> chunks = await PdfUtils.splitPdfByPageCount(
  filePath: 'doc.pdf',
  pageCount: 2,
);
```

### 2. Advanced PDF Viewer
```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => const BipPdfViewer(
      filePath: 'my_doc.pdf',
      title: 'Monthly Report',
    ),
  ),
);
```

### 3. Text & Metadata Extraction
```dart
final doc = await PDFDoc.fromPath('doc.pdf');
final String text = await doc.text;
print('Total pages: ${doc.length}');
print('Author: ${doc.info.author}');
```

### 4. Encrypting & Checking Validity
```dart
final File? secured = await PdfUtils.encryptPdf(
  filePath: 'doc.pdf',
  userPassword: 'my_password',
  allowPrinting: true,
);
final PdfValidity? validity = await PdfUtils.getValidity(secured!.path);
```

### 5. Generating an Invoice
```dart
final File pdfFile = await PdfInvoiceGenerator.generate(invoice);
```

---

## Showcase

### 🎨 Creation & Design
| Invoice Generation | Image to PDF | Advanced Watermark |
| :---: | :---: | :---: |
| ![Invoice Demo](doc/screenshots/invoice_generator.png) | ![App Home](doc/screenshots/image_to_pdf.png) | ![Watermarking](doc/screenshots/watermarking.png) |
| *Professional Invoices* | *Native Image-to-PDF* | *Advanced Branding* |

### 📄 Page Manipulation & Assembly
| Reorder & Delete | Insert Page/Image | Dynamic Numbering |
| :---: | :---: | :---: |
| ![Reorder/Delete](doc/screenshots/reorder.png) | ![Insert Page](doc/screenshots/insert.png) | ![Page Numbering](doc/screenshots/add_footer_header.png) |
| *Page Reorganization* | *Flexible Insertion* | *Headers & Footers* |

| Merge PDFs | Split PDFs | Page Resizing |
| :---: | :---: | :---: |
| ![Merge PDF](doc/screenshots/merge.png) | ![Split PDF](doc/screenshots/split.png) | ![Resize Page](doc/screenshots/resize_pages.png) |
| *Native High-Speed Merge* | *Selective Splitting* | *A4/Target Rescaling* |

### 🛠️ Utilities & Analysis
| Advanced Viewer | Lightweight Thumbnails | Security Status |
| :---: | :---: | :---: |
| ![PDF Viewer](doc/screenshots/pdf_viewer.png) | ![Thumbnails](doc/screenshots/get_thumbnails.png) | ![Security Status](doc/screenshots/check_security.png) |
| *BipPdfViewer* | *Fast Page Previews* | *Permission Analysis* |

| Native Printing | PDF Compression | Image Extraction |
| :---: | :---: | :---: |
| ![Native Print](doc/screenshots/print.png) | ![Compression](doc/screenshots/compress.png) | ![Extraction](doc/screenshots/pdf_to_images.png) |
| *System Print Dialog* | *Non-Rasterizing Optimization* | *Page to Image* |

---

## Documentation

Detailed guides are available in the **[doc/](doc/)** folder:
- **[PDF Compression](doc/compression.md)**
- **[PDF Viewer](doc/viewer.md)**
- **[Lightweight Thumbnails](doc/thumbnails.md)**
- **[Page Manipulation & Printing](doc/manipulation.md)**
- **[Watermarking](doc/watermarking.md)**
- **[Page Numbering & Headers](doc/page_numbering.md)**
- **[PDF Resizing](doc/resizing.md)**
- **[Security & Protection](doc/security.md)**
- **[Text Extraction](doc/text_extraction.md)**
- **[Splitting & Merging](doc/splitting.md)**
- **[Conversion & Extraction](doc/conversion.md)**
- **[PDF Info & Analysis](doc/info.md)**
- **[Invoice Generation](doc/invoice_generation.md)**

## Example App

Check the `example/` folder for a complete demonstration of all plugin features organized by category.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
Originally based on [pdf_utils](https://github.com/rashbip/pdf_utils) by rashbip (Rashidul Hasan Biplob).
