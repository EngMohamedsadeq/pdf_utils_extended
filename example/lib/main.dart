import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'features/invoice_feature.dart';
import 'features/image_to_pdf_feature.dart';
import 'features/pdf_to_image_feature.dart';
import 'features/merge_pdf_feature.dart';
import 'features/pdf_protection_feature.dart';
import 'features/text_extraction_feature.dart';
import 'features/compression_feature.dart';
import 'features/watermark_feature.dart';
import 'features/split_feature.dart';
import 'features/page_manipulation_feature.dart';
import 'features/info_feature.dart';
import 'features/viewer_feature.dart';
import 'features/thumbnails_feature.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PDF Utils Extended Example',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const MyHomePage(title: 'PDF Utils Extended'),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  String? _statusMessage;
  List<String> _extractedImages = [];

  void _onStatusChange(String message, {List<String>? previews}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      if (previews != null) {
        _extractedImages = previews;
      }
    });
  }

  void _clearResults() {
    setState(() {
      _statusMessage = null;
      _extractedImages = [];
    });
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(widget.title),
        actions: [
          if (_statusMessage != null || _extractedImages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_all_rounded),
              tooltip: 'Clear output',
              onPressed: _clearResults,
            ),
        ],
      ),
      body: Column(
        children: [
          if (_statusMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                border: Border(
                  bottom: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 18, color: Colors.teal),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: const TextStyle(fontSize: 13, color: Colors.black87),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_extractedImages.isNotEmpty) ...[
                    const Text(
                      'Extracted Previews',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 140,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _extractedImages.length,
                        itemBuilder: (context, index) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(_extractedImages[index]),
                                cacheWidth: 240,
                                fit: BoxFit.cover,
                                width: 100,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  _buildSectionHeader('Creation & Viewing', Icons.menu_book_rounded),
                  InvoiceFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  ViewerFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  ThumbnailsFeature(onStatusChange: _onStatusChange),

                  _buildSectionHeader('Compression & Optimization', Icons.compress_rounded),
                  CompressionFeature(onStatusChange: _onStatusChange),

                  _buildSectionHeader('Conversion', Icons.transform_rounded),
                  ImageToPdfFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  PdfToImageFeature(
                    onProgress: (msg, {previews}) =>
                        _onStatusChange(msg, previews: previews),
                  ),

                  _buildSectionHeader('Merge & Split', Icons.call_split_rounded),
                  MergePdfFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  SplitFeature(onStatusChange: _onStatusChange),

                  _buildSectionHeader('Page Manipulation & Overlays', Icons.edit_document),
                  WatermarkFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  PageManipulationFeature(onStatusChange: _onStatusChange),

                  _buildSectionHeader('Security, Info & Text', Icons.security_rounded),
                  PdfProtectionFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  TextExtractionFeature(onStatusChange: _onStatusChange),
                  const SizedBox(height: 10),
                  InfoFeature(onStatusChange: _onStatusChange),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
