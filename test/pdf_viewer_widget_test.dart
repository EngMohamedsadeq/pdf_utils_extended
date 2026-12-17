import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pluginChannel = MethodChannel('pdf_utils_extended');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pdf_viewer_test_');
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getTemporaryDirectory') {
        return tempDir.path;
      }
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pluginChannel, null);
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('BipPdfViewer widget', () {
    testWidgets('renders title and action buttons according to flags', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BipPdfViewer(
            filePath: '/tmp/nonexistent.pdf',
            title: 'Test Report',
            showPrint: true,
            showThumbnails: true,
          ),
        ),
      );

      expect(find.text('Test Report'), findsOneWidget);
      expect(find.byIcon(Icons.print_outlined), findsOneWidget);
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: BipPdfViewer(
            filePath: '/tmp/nonexistent.pdf',
            title: 'Minimal Viewer',
            showPrint: false,
            showThumbnails: false,
          ),
        ),
      );

      expect(find.text('Minimal Viewer'), findsOneWidget);
      expect(find.byIcon(Icons.print_outlined), findsNothing);
      expect(find.byIcon(Icons.grid_view_rounded), findsNothing);
    });

    testWidgets('print button invokes printPdf and shows SnackBar on error', (tester) async {
      String? calledMethod;
      messenger.setMockMethodCallHandler(pluginChannel, (call) async {
        calledMethod = call.method;
        throw PlatformException(code: 'PDF_ERROR', message: 'Printer unavailable');
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: BipPdfViewer(
            filePath: '/tmp/doc.pdf',
            title: 'Print Test',
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.print_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(calledMethod, 'printPdf');
      expect(find.textContaining('Unable to print PDF'), findsOneWidget);
    });

    testWidgets('thumbnails button opens bottom sheet and requests thumbnails', (tester) async {
      String? calledMethod;
      messenger.setMockMethodCallHandler(pluginChannel, (call) async {
        calledMethod = call.method;
        return <String>[];
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: BipPdfViewer(
            filePath: '/tmp/doc.pdf',
            title: 'Thumbs Test',
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (int i = 0; i < 5 && calledMethod == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }

      expect(calledMethod, 'pdfToImages');
      expect(find.text('Outline & Thumbnails'), findsOneWidget);
    });
  });
}
