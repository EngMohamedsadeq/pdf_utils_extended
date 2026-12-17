import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('pdf_utils_extended');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('PdfValidity', () {
    test('fromList parses all 5 boolean flags accurately', () {
      final validity = PdfValidity.fromList([true, true, false, true, false]);
      expect(validity.isValid, isTrue);
      expect(validity.isOwnerPasswordProtected, isTrue);
      expect(validity.isOpenPasswordProtected, isFalse);
      expect(validity.isPrintingAllowed, isTrue);
      expect(validity.isModifyContentsAllowed, isFalse);
      expect(validity.toString(), contains('isValid: true'));
    });

    test('fromList handles short or null-containing lists safely', () {
      final validity = PdfValidity.fromList([true, null]);
      expect(validity.isValid, isTrue);
      expect(validity.isOwnerPasswordProtected, isFalse);
      expect(validity.isOpenPasswordProtected, isFalse);
      expect(validity.isPrintingAllowed, isFalse);
      expect(validity.isModifyContentsAllowed, isFalse);
    });
  });

  group('PdfPageSize', () {
    test('fromList parses both int and double numeric values', () {
      final sizeFromDoubles = PdfPageSize.fromList([1.0, 595.0, 842.0]);
      expect(sizeFromDoubles.pageNumber, 1);
      expect(sizeFromDoubles.width, 595.0);
      expect(sizeFromDoubles.height, 842.0);

      final sizeFromInts = PdfPageSize.fromList([2, 612, 792]);
      expect(sizeFromInts.pageNumber, 2);
      expect(sizeFromInts.width, 612.0);
      expect(sizeFromInts.height, 792.0);
      expect(sizeFromInts.toString(), contains('page: 2'));
    });

    test('fromList throws FormatException when list has fewer than 3 elements', () {
      expect(() => PdfPageSize.fromList([1, 595]), throwsFormatException);
    });
  });

  group('PDFDoc & PDFDocInfo', () {
    test('parses metadata with String keywords and ISO dates (iOS style)', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initDoc') {
          expect(call.arguments['path'], '/tmp/sample.pdf');
          expect(call.arguments['password'], 'secret');
          return {
            'length': 3,
            'info': {
              'author': 'Alice',
              'creationDate': '2026-01-15 10:30:00',
              'modificationDate': '2026-02-20 14:45:00',
              'creator': 'CreatorApp',
              'producer': 'PDFKit',
              'keywords': 'flutter, pdf, dart',
              'title': 'Sample Title',
              'subject': 'Sample Subject',
            },
          };
        }
        if (call.method == 'getDocText') {
          expect(call.arguments['missingPagesNumbers'], [1, 2, 3]);
          return ['Page 1 text', 'Page 2 text', 'Page 3 text'];
        }
        if (call.method == 'getDocPageText') {
          return 'Single page ${call.arguments['number']}';
        }
        return null;
      });

      final doc = await PDFDoc.fromPath('/tmp/sample.pdf', password: 'secret');
      expect(doc.length, 3);
      expect(doc.info.author, 'Alice');
      expect(doc.info.title, 'Sample Title');
      expect(doc.info.subject, 'Sample Subject');
      expect(doc.info.creator, 'CreatorApp');
      expect(doc.info.producer, 'PDFKit');
      expect(doc.info.keywords, ['flutter', 'pdf', 'dart']);
      expect(doc.info.creationDate, DateTime(2026, 1, 15, 10, 30, 0));
      expect(doc.info.modificationDate, DateTime(2026, 2, 20, 14, 45, 0));

      expect(await doc.text, 'Page 1 text\nPage 2 text\nPage 3 text');
      expect(await doc.pageAt(2).text, 'Single page 2');
      expect(() => doc.pageAt(0), throwsRangeError);
      expect(() => doc.pageAt(4), throwsRangeError);
    });

    test('parses metadata with List keywords, epoch timestamps, and empty strings (Android style)', () async {
      final epochMs = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initDoc') {
          return {
            'length': 0,
            'info': {
              'author': '',
              'creationDate': epochMs.toString(),
              'modificationDate': '',
              'creator': '',
              'producer': 'PDFBox',
              'keywords': ['tag1', 'tag2'],
              'title': '',
              'subject': null,
            },
          };
        }
        return null;
      });

      final doc = await PDFDoc.fromPath('/tmp/empty.pdf');
      expect(doc.length, 0);
      expect(doc.info.author, isNull);
      expect(doc.info.title, isNull);
      expect(doc.info.subject, isNull);
      expect(doc.info.producer, 'PDFBox');
      expect(doc.info.keywords, ['tag1', 'tag2']);
      expect(
        doc.info.creationDate,
        DateTime.fromMillisecondsSinceEpoch(epochMs),
      );
      expect(doc.info.modificationDate, isNull);
      expect(await doc.text, '');
    });

    test('throws UnsupportedError when plugin is not registered', () async {
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(
        PDFDoc.fromPath('/tmp/sample.pdf'),
        throwsUnsupportedError,
      );
    });

    test('rethrows PlatformException on native init failure', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'PDF_ERROR', message: 'Corrupt PDF');
      });
      await expectLater(
        PDFDoc.fromPath('/tmp/bad.pdf'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('Invoice models', () {
    test('constructs Invoice, InvoiceInfo, InvoiceItem, Customer, and Supplier', () {
      final now = DateTime(2026, 5, 1);
      final invoice = Invoice(
        info: InvoiceInfo(
          description: 'Monthly services',
          number: 'INV-001',
          date: now,
          dueDate: now.add(const Duration(days: 7)),
        ),
        supplier: const Supplier(
          name: 'Acme Corp',
          address: '123 Main St',
          paymentInfo: 'IBAN-123',
          phone: '123456',
          email: 'billing@acme.com',
          website: 'https://acme.com',
        ),
        customer: const Customer(
          name: 'John Doe',
          address: '456 Oak Ave',
          phone: '789012',
          email: 'john@example.com',
        ),
        items: [
          InvoiceItem(
            description: 'Consulting',
            date: now,
            quantity: 2,
            vat: 0.15,
            unitPrice: 100.0,
          ),
        ],
      );

      expect(invoice.currencySymbol, '\$');
      expect(invoice.items.length, 1);
      expect(invoice.supplier.name, 'Acme Corp');
      expect(invoice.customer.name, 'John Doe');
    });
  });
}
