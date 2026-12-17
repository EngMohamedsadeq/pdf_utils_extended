import 'package:flutter/services.dart';

class PDFDoc {
  static const MethodChannel _channel = MethodChannel('pdf_utils_extended');

  final String path;
  final String password;
  int? _length;
  PDFDocInfo? _info;

  PDFDoc._({required this.path, this.password = ""});

  static Future<PDFDoc> fromPath(String path, {String password = ""}) async {
    final doc = PDFDoc._(path: path, password: password);
    await doc._init();
    return doc;
  }

  Future<void> _init() async {
    try {
      final Map<dynamic, dynamic>? data =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('initDoc', {
        'path': path,
        'password': password,
      });
      if (data != null) {
        _length = (data['length'] as num?)?.toInt();
        final infoMap = data['info'] as Map<dynamic, dynamic>?;
        if (infoMap != null) {
          _info = PDFDocInfo._fromMap(infoMap);
        }
      }
    } on MissingPluginException {
      throw UnsupportedError('PDFDoc is not supported on this platform.');
    } on PlatformException catch (e) {
      throw PlatformException(
        code: e.code,
        message: 'Failed to initialize PDF document: ${e.message}',
        details: e.details,
      );
    }
  }

  int get length => _length ?? 0;
  PDFDocInfo get info => _info ?? PDFDocInfo._empty();

  Future<String> get text async {
    if (length == 0) return "";
    try {
      final List<int> pages = List.generate(length, (index) => index + 1);
      final List<dynamic>? texts =
          await _channel.invokeMethod<List<dynamic>>('getDocText', {
        'path': path,
        'missingPagesNumbers': pages,
        'password': password,
      });
      return texts?.whereType<String>().join("\n") ?? "";
    } on MissingPluginException {
      throw UnsupportedError('Text extraction is not supported on this platform.');
    }
  }

  PDFPage pageAt(int index) {
    if (index < 1 || index > length) {
      throw RangeError.range(index, 1, length, "index", "Page index out of range");
    }
    return PDFPage._(this, index);
  }
}

class PDFPage {
  final PDFDoc doc;
  final int number;

  PDFPage._(this.doc, this.number);

  Future<String> get text async {
    try {
      final String? text =
          await PDFDoc._channel.invokeMethod<String>('getDocPageText', {
        'path': doc.path,
        'number': number,
        'password': doc.password,
      });
      return text ?? "";
    } on MissingPluginException {
      throw UnsupportedError('Page text extraction is not supported on this platform.');
    }
  }
}

class PDFDocInfo {
  final String? author;
  final DateTime? creationDate;
  final DateTime? modificationDate;
  final String? creator;
  final String? producer;
  final List<String> keywords;
  final String? title;
  final String? subject;

  const PDFDocInfo._({
    this.author,
    this.creationDate,
    this.modificationDate,
    this.creator,
    this.producer,
    this.keywords = const [],
    this.title,
    this.subject,
  });

  factory PDFDocInfo._empty() => const PDFDocInfo._();

  factory PDFDocInfo._fromMap(Map<dynamic, dynamic> map) {
    String? nonEmptyString(dynamic value) {
      if (value is String && value.isNotEmpty) return value;
      return null;
    }

    return PDFDocInfo._(
      author: nonEmptyString(map['author']),
      creationDate: _parseDate(map['creationDate']),
      modificationDate: _parseDate(map['modificationDate']),
      creator: nonEmptyString(map['creator']),
      producer: nonEmptyString(map['producer']),
      keywords: _parseKeywords(map['keywords']),
      title: nonEmptyString(map['title']),
      subject: nonEmptyString(map['subject']),
    );
  }

  static List<String> _parseKeywords(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (raw is String) {
      if (raw.trim().isEmpty) return const [];
      return raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static DateTime? _parseDate(dynamic date) {
    if (date == null || date == "") return null;
    try {
      if (date is num) {
        return DateTime.fromMillisecondsSinceEpoch(date.toInt());
      }
      if (date is String) {
        if (date.contains("-")) {
          return DateTime.tryParse(date);
        }
        final ms = int.tryParse(date);
        if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
      }
    } catch (_) {}
    return null;
  }
}
