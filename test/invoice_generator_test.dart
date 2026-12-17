import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pdf_invoice_test_');
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getTemporaryDirectory') {
        return tempDir.path;
      }
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Invoice buildSampleInvoice({
    required String number,
    required List<InvoiceItem> items,
    String? customQrPath,
  }) {
    final now = DateTime(2026, 3, 15);
    return Invoice(
      info: InvoiceInfo(
        description: 'Software Development Services',
        number: number,
        date: now,
        dueDate: now.add(const Duration(days: 14)),
      ),
      supplier: const Supplier(
        name: 'Tech Studio',
        address: '100 Innovation Way',
        paymentInfo: 'Bank Transfer #1234',
        phone: '+1 555 0100',
        email: 'billing@techstudio.dev',
        website: 'https://techstudio.dev',
      ),
      customer: const Customer(
        name: 'Jane Smith',
        address: '200 Client Blvd',
        phone: '+1 555 0200',
        email: 'jane@client.org',
      ),
      items: items,
      currencySymbol: '\$',
      customQrPath: customQrPath,
    );
  }

  group('PdfInvoiceGenerator', () {
    test('generates a valid PDF for multi-item invoice with mixed VAT rates', () async {
      final now = DateTime(2026, 3, 15);
      final invoice = buildSampleInvoice(
        number: 'INV-2026-001',
        items: [
          InvoiceItem(
            description: 'Design',
            date: now,
            quantity: 2,
            vat: 0.15,
            unitPrice: 100.0,
          ),
          InvoiceItem(
            description: 'Hosting',
            date: now,
            quantity: 1,
            vat: 0.0,
            unitPrice: 50.0,
          ),
        ],
      );

      final file = await PdfInvoiceGenerator.generate(invoice);
      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      expect(bytes.length, greaterThan(100));
      // Valid PDF magic header "%PDF-"
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });

    test('handles empty items list without crashing', () async {
      final invoice = buildSampleInvoice(number: 'INV-EMPTY', items: const []);
      final file = await PdfInvoiceGenerator.generate(invoice);
      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });

    test('sanitizes unsafe invoice number characters in output filename', () async {
      final invoice = buildSampleInvoice(
        number: 'INV/2026:001*test',
        items: const [],
      );
      final file = await PdfInvoiceGenerator.generate(invoice);
      expect(await file.exists(), isTrue);
      expect(file.path, contains('invoice_INV_2026_001_test.pdf'));
    });

    test('falls back to QR barcode when customQrPath does not exist', () async {
      final invoice = buildSampleInvoice(
        number: 'INV-NO-QR',
        items: const [],
        customQrPath: '${tempDir.path}${Platform.pathSeparator}nonexistent.png',
      );
      final file = await PdfInvoiceGenerator.generate(invoice);
      expect(await file.exists(), isTrue);
    });
  });
}
