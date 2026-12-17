import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('pdf_utils_extended');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tempDir;
  late List<MethodCall> recordedCalls;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pdf_utils_test_');
    recordedCalls = [];
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getTemporaryDirectory') {
        return tempDir.path;
      }
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('PdfUtils MethodChannel contract', () {
    test('splitPdfByPageCount & splitPdfByPageNumbers', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return ['/tmp/part1.pdf', '/tmp/part2.pdf'];
      });

      final byCount = await PdfUtils.splitPdfByPageCount(
        filePath: '/tmp/in.pdf',
        pageCount: 2,
      );
      expect(byCount.map((f) => f.path), ['/tmp/part1.pdf', '/tmp/part2.pdf']);
      expect(recordedCalls.last.method, 'splitPdfByPageCount');
      expect(recordedCalls.last.arguments, {
        'filePath': '/tmp/in.pdf',
        'pageCount': 2,
      });

      final byNumbers = await PdfUtils.splitPdfByPageNumbers(
        filePath: '/tmp/in.pdf',
        pageNumbers: [2, 5],
      );
      expect(byNumbers.length, 2);
      expect(recordedCalls.last.method, 'splitPdfByPageNumbers');
      expect(recordedCalls.last.arguments, {
        'filePath': '/tmp/in.pdf',
        'pageNumbers': [2, 5],
      });
    });

    test('manipulatePages sends reorder, delete, and rotate list', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return '/tmp/manipulated.pdf';
      });

      final file = await PdfUtils.manipulatePages(
        filePath: '/tmp/in.pdf',
        reorder: [2, 1],
        delete: [3],
        rotate: {1: 90, 2: 180},
      );
      expect(file?.path, '/tmp/manipulated.pdf');
      expect(recordedCalls.single.method, 'handlePageManipulation');
      expect(recordedCalls.single.arguments, {
        'filePath': '/tmp/in.pdf',
        'reorder': [2, 1],
        'delete': [3],
        'rotate': [
          {'pageNumber': 1, 'rotationAngle': 90},
          {'pageNumber': 2, 'rotationAngle': 180},
        ],
      });
    });

    test('compressPdf sends quality, scale, and unEmbedFonts', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return '/tmp/compressed.pdf';
      });

      final file = await PdfUtils.compressPdf(
        filePath: '/tmp/large.pdf',
        quality: 60,
        scale: 0.7,
        unEmbedFonts: true,
      );
      expect(file?.path, '/tmp/compressed.pdf');
      expect(recordedCalls.single.method, 'compressPdf');
      expect(recordedCalls.single.arguments, {
        'filePath': '/tmp/large.pdf',
        'quality': 60,
        'scale': 0.7,
        'unEmbedFonts': true,
      });
    });

    test('addWatermark converts all PdfWatermarkPlacement enums to UPPER_SNAKE_CASE', () async {
      final expected = {
        PdfWatermarkPlacement.topLeft: 'TOP_LEFT',
        PdfWatermarkPlacement.topCenter: 'TOP_CENTER',
        PdfWatermarkPlacement.topRight: 'TOP_RIGHT',
        PdfWatermarkPlacement.centerLeft: 'CENTER_LEFT',
        PdfWatermarkPlacement.center: 'CENTER',
        PdfWatermarkPlacement.centerRight: 'CENTER_RIGHT',
        PdfWatermarkPlacement.bottomLeft: 'BOTTOM_LEFT',
        PdfWatermarkPlacement.bottomCenter: 'BOTTOM_CENTER',
        PdfWatermarkPlacement.bottomRight: 'BOTTOM_RIGHT',
        PdfWatermarkPlacement.custom: 'CUSTOM',
      };

      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return '/tmp/watermarked.pdf';
      });

      for (final entry in expected.entries) {
        await PdfUtils.addWatermark(
          filePath: '/tmp/in.pdf',
          text: 'CONFIDENTIAL',
          placement: entry.key,
          customX: 10,
          customY: 20,
        );
        expect(recordedCalls.last.method, 'addWatermark');
        expect(recordedCalls.last.arguments['placement'], entry.value);
      }
    });

    test('addPageNumbers converts all PdfTextPlacement enums to UPPER_SNAKE_CASE', () async {
      final expected = {
        PdfTextPlacement.topLeft: 'TOP_LEFT',
        PdfTextPlacement.topCenter: 'TOP_CENTER',
        PdfTextPlacement.topRight: 'TOP_RIGHT',
        PdfTextPlacement.bottomLeft: 'BOTTOM_LEFT',
        PdfTextPlacement.bottomCenter: 'BOTTOM_CENTER',
        PdfTextPlacement.bottomRight: 'BOTTOM_RIGHT',
      };

      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return '/tmp/numbered.pdf';
      });

      for (final entry in expected.entries) {
        await PdfUtils.addPageNumbers(
          filePath: '/tmp/in.pdf',
          customText: 'Page {n} of {total}',
          placement: entry.key,
          pages: [1, 2],
        );
        expect(recordedCalls.last.method, 'addPageNumbers');
        expect(recordedCalls.last.arguments['placement'], entry.value);
        expect(recordedCalls.last.arguments['pages'], [1, 2]);
      }
    });

    test('encryptPdf, decryptPdf, and getValidity', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'encryptPdf':
            return '/tmp/enc.pdf';
          case 'decryptPdf':
            return '/tmp/dec.pdf';
          case 'getValidityAndProtection':
            return [true, true, true, false, false];
          default:
            return null;
        }
      });

      final enc = await PdfUtils.encryptPdf(
        filePath: '/tmp/in.pdf',
        ownerPassword: 'owner',
        userPassword: 'user',
        allowPrinting: false,
        allowCopy: false,
        useAes128: true,
      );
      expect(enc?.path, '/tmp/enc.pdf');
      expect(recordedCalls.last.arguments['permissions']['allowPrinting'], false);
      expect(recordedCalls.last.arguments['permissions']['allowCopy'], false);
      expect(recordedCalls.last.arguments['permissions']['aes128'], true);

      final dec = await PdfUtils.decryptPdf('/tmp/enc.pdf', password: 'user');
      expect(dec?.path, '/tmp/dec.pdf');

      final validity = await PdfUtils.getValidity('/tmp/enc.pdf', password: '');
      expect(validity?.isValid, isTrue);
      expect(validity?.isOpenPasswordProtected, isTrue);
      expect(validity?.isPrintingAllowed, isFalse);
    });

    test('mergePdfs, imagesToPdfs, getPagesSize, resizePdf, removeBlankPages, printPdf', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'mergePdfs':
            return '/tmp/merged.pdf';
          case 'nativeImagesToPdf':
            return ['/tmp/img1.pdf'];
          case 'getPagesSize':
            return [
              [1.0, 595.0, 842.0],
              [2, 612, 792],
            ];
          case 'resizePdf':
            return '/tmp/resized.pdf';
          case 'removeBlankPages':
            return '/tmp/cleaned.pdf';
          case 'printPdf':
            return null;
          default:
            return null;
        }
      });

      expect((await PdfUtils.mergePdfs(['/a.pdf', '/b.pdf']))?.path, '/tmp/merged.pdf');
      expect(
        (await PdfUtils.imagesToPdfs(imagesPath: ['/a.jpg'], createSinglePdf: true)).single.path,
        '/tmp/img1.pdf',
      );
      final sizes = await PdfUtils.getPagesSize('/tmp/in.pdf');
      expect(sizes.length, 2);
      expect(sizes[0].width, 595.0);
      expect(sizes[1].pageNumber, 2);

      expect(
        (await PdfUtils.resizePdf(filePath: '/tmp/in.pdf', width: 595, height: 842, pages: [1]))?.path,
        '/tmp/resized.pdf',
      );
      expect((await PdfUtils.removeBlankPages(filePath: '/tmp/in.pdf'))?.path, '/tmp/cleaned.pdf');

      await PdfUtils.printPdf(filePath: '/tmp/in.pdf', jobName: 'My Job');
      expect(recordedCalls.last.method, 'printPdf');
      expect(recordedCalls.last.arguments, {
        'filePath': '/tmp/in.pdf',
        'jobName': 'My Job',
      });
    });

    test('addPage resolves index, beforePage, afterPage, and clamps negative index', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return '/tmp/inserted.pdf';
      });

      await PdfUtils.addPage(filePath: '/a.pdf', insertPath: '/b.pdf', beforePage: 1);
      expect(recordedCalls.last.arguments['index'], 0);

      await PdfUtils.addPage(filePath: '/a.pdf', insertPath: '/b.pdf', afterPage: 2);
      expect(recordedCalls.last.arguments['index'], 2);

      await PdfUtils.addPage(filePath: '/a.pdf', insertPath: '/b.pdf', index: -5);
      expect(recordedCalls.last.arguments['index'], 0);
    });

    test('pdfToImages, getPdfThumbnails, and pdfToLongImage', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'pdfToImages') {
          return ['${call.arguments['outputDirectory']}/page_1.jpg'];
        }
        if (call.method == 'pdfToLongImage') {
          return call.arguments['outputPath'];
        }
        return null;
      });

      final outDir = '${tempDir.path}${Platform.pathSeparator}imgs';
      final images = await PdfUtils.pdfToImages(
        pdfPath: '/tmp/in.pdf',
        outputDirectory: outDir,
        imgFormat: 'JPG',
        scale: 2.0,
        quality: 85,
        pagesIndex: [0],
      );
      expect(images.length, 1);
      expect(await Directory(outDir).exists(), isTrue);
      expect(recordedCalls.last.arguments['config']['imgFormat'], 'jpg');

      final thumbs = await PdfUtils.getPdfThumbnails(
        filePath: '/tmp/in.pdf',
        page: 2,
        scale: 0.4,
        quality: 50,
      );
      expect(thumbs.length, 1);
      expect(recordedCalls.last.arguments['config']['pagesIndex'], [1]);

      final longImg = await PdfUtils.pdfToLongImage(
        pdfPath: '/tmp/in.pdf',
        outputPath: '${tempDir.path}${Platform.pathSeparator}long.png',
        scale: 1.5,
        quality: 80,
        imgFormat: 'PNG',
      );
      expect(longImg?.path, endsWith('long.png'));
      expect(recordedCalls.last.arguments['config']['imgFormat'], 'png');
      expect(recordedCalls.last.arguments['config']['scale'], 1.5);
    });

    test('getPageCount, getFullText, getPageText, and getDocInfo', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'getPageCount':
            return 4;
          case 'initDoc':
            return {
              'length': 2,
              'info': {
                'author': 'Bob',
                'title': 'Report',
                'keywords': 'a, b',
              },
            };
          case 'getDocText':
            return ['Hello', 'World'];
          case 'getDocPageText':
            return 'Page ${call.arguments['number']}';
          default:
            return null;
        }
      });

      expect(await PdfUtils.getPageCount('/tmp/in.pdf'), 4);
      expect(await PdfUtils.getFullText('/tmp/in.pdf'), 'Hello\nWorld');
      expect(await PdfUtils.getPageText('/tmp/in.pdf', 2), 'Page 2');
      expect(await PdfUtils.getPageText('/tmp/in.pdf', 99), '');

      final info = await PdfUtils.getDocInfo('/tmp/in.pdf');
      expect(info['author'], 'Bob');
      expect(info['title'], 'Report');
      expect(info['keywords'], ['a', 'b']);
    });

    test('error handling maps MissingPluginException and UNSUPPORTED to UnsupportedError', () async {
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(
        PdfUtils.mergePdfs(['/a.pdf']),
        throwsUnsupportedError,
      );

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'PDF_ERROR',
          message: 'unEmbedFonts is not supported natively on iOS',
        );
      });
      await expectLater(
        PdfUtils.compressPdf(filePath: '/a.pdf', unEmbedFonts: true),
        throwsUnsupportedError,
      );

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'PDF_ERROR', message: 'File does not exist');
      });
      await expectLater(
        PdfUtils.compressPdf(filePath: '/missing.pdf'),
        throwsA(isA<PlatformException>()),
      );
    });
  });
}
