# PDF Security

`pdf_utils_extended` provides encryption, decryption, and security permission analysis.

## Password Protection
![Lock Unlock PDFs](screenshots/lock_unlock.png)
*Figure: Encrypting and Decrypting PDFs.*

## Permission Analysis
![Security Status](screenshots/check_security.png)
*Figure: Checking PDF validity and detailed security permissions.*

## PDF Validity & Security Checks
Verify if a PDF is valid and see what permissions it has.

```dart
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

void check() async {
  final validity = await PdfUtils.getValidity('/path/to/my_doc.pdf');
  
  if (validity != null) {
    print('Is Valid: ${validity.isValid}');
    print('Owner Protected: ${validity.isOwnerPasswordProtected}');
    print('Open Protected: ${validity.isOpenPasswordProtected}');
    print('Printing Allowed: ${validity.isPrintingAllowed}');
    print('Modifying Allowed: ${validity.isModifyContentsAllowed}');
  }
}
```

## Encryption
Add password protection and fine-tune your PDF permissions.

```dart
void encrypt() async {
  final encrypted = await PdfUtils.encryptPdf(
    filePath: '/path/to/my_doc.pdf',
    userPassword: 'open-password',
    ownerPassword: 'admin-password',
    allowPrinting: false,           // Prevent printing
    allowModifyContents: false,     // Prevent page modifications (Android)
    allowCopy: false,               // Prevent text extraction
    allowModifyAnnotations: false,  // Prevent annotation edits (Android)
    allowFillIn: false,             // Prevent form filling (Android)
    allowScreenReaders: true,       // Accessibility extraction (Android)
    allowAssembly: false,           // Prevent page assembly (Android)
    allowDegradedPrinting: false,   // Prevent degraded printing (Android)
    useAes128: true,                // Use 128-bit AES encryption
  );
  
  if (encrypted != null) {
    print('Encrypted PDF saved at: ${encrypted.path}');
  }
}
```

> **Platform Note (iOS):** iOS CoreGraphics natively enforces `allowPrinting`, `allowCopy`, and 128-bit encryption. Granular permissions (`allowModifyContents`, `allowModifyAnnotations`, `allowFillIn`, `allowScreenReaders`, `allowAssembly`, `allowDegradedPrinting`) are enforced on Android via PDFBox. Both platforms always write to a new temporary file without modifying the original.

## Decryption
Unlock protected PDFs with the correct password.

```dart
void decrypt() async {
  final decrypted = await PdfUtils.decryptPdf(
    '/path/to/protected_doc.pdf',
    password: 'open-password',
  );
  
  if (decrypted != null) {
    print('Unlocked PDF saved at: ${decrypted.path}');
  }
}
```
