import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';
import 'package:open_filex/open_filex.dart';
import 'package:file_picker/file_picker.dart';

class CompressionFeature extends StatefulWidget {
  final Function(String) onStatusChange;
  const CompressionFeature({super.key, required this.onStatusChange});

  @override
  State<CompressionFeature> createState() => _CompressionFeatureState();
}

class _CompressionFeatureState extends State<CompressionFeature> {
  int _quality = 60;
  double _scale = 0.7;
  bool _unEmbedFonts = false;

  Future<void> _compressPdf() async {
    final PlatformFile? pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (pickedFile?.path == null) return;

    final sourceFile = File(pickedFile!.path!);
    final originalBytes = await sourceFile.length();

    widget.onStatusChange(
      'Compressing PDF (quality: $_quality, scale: ${_scale.toStringAsFixed(1)}, '
      'unEmbedFonts: $_unEmbedFonts)...',
    );
    try {
      final file = await PdfUtils.compressPdf(
        filePath: sourceFile.path,
        quality: _quality,
        scale: _scale,
        unEmbedFonts: _unEmbedFonts,
      );
      if (file != null) {
        final compressedBytes = await file.length();
        final savedPct = originalBytes > 0
            ? ((1 - (compressedBytes / originalBytes)) * 100).clamp(0, 100)
            : 0.0;
        widget.onStatusChange(
          'Compressed: ${_formatBytes(originalBytes)} -> ${_formatBytes(compressedBytes)} '
          '(-${savedPct.toStringAsFixed(1)}%)\n${file.path}',
        );
        await OpenFilex.open(file.path);
      } else {
        widget.onStatusChange('Compression failed.');
      }
    } catch (e) {
      widget.onStatusChange('Error compressing PDF: $e');
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      color: Colors.brown.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.compress, size: 36, color: Colors.brown.shade700),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Compress PDF',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Optimize embedded images while preserving text, links & transparency.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('Quality: $_quality%', style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: _quality.toDouble(),
                    min: 10,
                    max: 100,
                    divisions: 9,
                    onChanged: (v) => setState(() => _quality = v.round()),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text('Scale: ${_scale.toStringAsFixed(1)}x', style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: _scale,
                    min: 0.3,
                    max: 1.0,
                    divisions: 7,
                    onChanged: (v) => setState(() => _scale = double.parse(v.toStringAsFixed(1))),
                  ),
                ),
              ],
            ),
            if (Platform.isAndroid)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Un-embed Standard 14 Fonts (Android)',
                  style: TextStyle(fontSize: 12),
                ),
                value: _unEmbedFonts,
                onChanged: (v) => setState(() => _unEmbedFonts = v),
              ),
            const SizedBox(height: 4),
            FilledButton.tonalIcon(
              onPressed: _compressPdf,
              icon: const Icon(Icons.compress_rounded),
              label: const Text('Pick PDF & Compress'),
            ),
          ],
        ),
      ),
    );
  }
}
