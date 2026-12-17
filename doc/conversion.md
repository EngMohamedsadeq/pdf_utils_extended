# PDF Conversion

Converting images to PDFs and extracting pages as images are high-performance native operations in `pdf_utils_extended` powered by **PDFBox / PdfRenderer** on Android and **PDFKit / CoreGraphics** on iOS.

## Image to PDF

Combine multiple images into a single PDF or generate one PDF per image.

```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

Future<void> convertImages() async {
  final images = ['/path/to/image1.jpg', '/path/to/image2.png'];

  // Create one single PDF from all images (set false for one PDF per image)
  final files = await PdfUtils.imagesToPdfs(
    imagesPath: images,
    createSinglePdf: true,
  );

  if (files.isNotEmpty) {
    print('Generated PDF at: ${files.first.path}');
  }
}
```

## PDF to Images

Extract individual pages from a PDF document as JPEG or PNG images.

```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

Future<void> extractImages() async {
  final imagePaths = await PdfUtils.pdfToImages(
    pdfPath: '/path/to/my_doc.pdf',
    outputDirectory: '/output/path',
    scale: 2.0,          // Render scale (default: 3.0)
    quality: 85,         // JPEG quality 1–100 (default: 90)
    imgFormat: 'jpg',    // 'jpg' or 'png' (default: 'jpg')
    pagesIndex: [0, 1],  // Optional 0-based page indices (null = all pages)
  );

  print('Extracted ${imagePaths.length} images.');
}
```

## PDF to Long Image

Stitch all (or selected) pages vertically into one long image. Large documents automatically apply a memory-safe scale cap to prevent out-of-memory crashes.

```dart
Future<void> longImage() async {
  final longImage = await PdfUtils.pdfToLongImage(
    pdfPath: '/path/to/my_doc.pdf',
    outputPath: '/output/path/final_long_image.jpg',
    scale: 2.0,          // Optional (default: 3.0)
    quality: 85,         // Optional (default: 90)
    imgFormat: 'jpg',    // Optional: 'jpg' or 'png' (default: 'jpg')
    pagesIndex: null,    // Optional 0-based page indices
  );

  if (longImage != null) {
    print('Long image saved at: ${longImage.path}');
  }
}
```
