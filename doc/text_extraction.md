# Text Extraction

`pdf_utils_extended` provides native text and metadata extraction using **PDFBox** on Android and **PDFKit** on iOS.

![Text Extraction](screenshots/extract_text.png)
*Figure: Extracting text from specific pages or full documents.*

## Using `PDFDoc`

The `PDFDoc` class extracts full document text, single-page text (1-indexed), and document metadata.

### Full Text Extraction

```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

Future<void> extractFullText() async {
  final doc = await PDFDoc.fromPath('/path/to/my_doc.pdf');
  final text = await doc.text;
  print('Extracted Text:\n$text');
}
```

### Single-Page Extraction & Convenience Helpers

```dart
// Via PDFDoc (1-based page index)
final String pageText = await doc.pageAt(1).text;

// Or directly via PdfUtils helpers
final String fullText = await PdfUtils.getFullText('/path/to/my_doc.pdf');
final String firstPageText = await PdfUtils.getPageText('/path/to/my_doc.pdf', 1);
```

### Metadata Retrieval

```dart
final info = doc.info;
print('Title: ${info.title}');
print('Author: ${info.author}');
print('Creation Date: ${info.creationDate}');
print('Keywords: ${info.keywords}');
```

### Encrypted PDFs

```dart
final doc = await PDFDoc.fromPath(
  '/path/to/protected.pdf',
  password: 'my-secret-password',
);
final text = await doc.text;
```
