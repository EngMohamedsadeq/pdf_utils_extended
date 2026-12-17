// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:pdf_utils_extended/pdf_utils_extended.dart';
import 'package:file_picker/file_picker.dart';

class InfoFeature extends StatefulWidget {
  final Function(String) onStatusChange;
  const InfoFeature({super.key, required this.onStatusChange});

  @override
  State<InfoFeature> createState() => _InfoFeatureState();
}

class _InfoFeatureState extends State<InfoFeature> {
  Future<void> _checkValidity() async {
    final PlatformFile? pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (pickedFile?.path == null) return;

    widget.onStatusChange('Analyzing PDF...');
    try {
      final validity = await PdfUtils.getValidity(pickedFile!.path!);
      if (validity != null) {
        final msg = 'Is Valid: ${validity.isValid}\n'
            'Owner Protected: ${validity.isOwnerPasswordProtected}\n'
            'Open Protected: ${validity.isOpenPasswordProtected}\n'
            'Printing Allowed: ${validity.isPrintingAllowed}\n'
            'Modifying Allowed: ${validity.isModifyContentsAllowed}';
        widget.onStatusChange(msg);
      }
    } catch (e) {
      widget.onStatusChange('Error checking validity: $e');
    }
  }

  Future<void> _getPageSizes() async {
    final PlatformFile? pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (pickedFile?.path == null) return;

    widget.onStatusChange('Fetching page sizes...');
    try {
      final sizes = await PdfUtils.getPagesSize(pickedFile!.path!);
      String msg = 'Found ${sizes.length} pages:';
      for (final size in sizes.take(5)) {
        msg += '\nPage ${size.pageNumber}: ${size.width.toInt()}x${size.height.toInt()}';
      }
      if (sizes.length > 5) msg += '\n... and ${sizes.length - 5} more.';
      widget.onStatusChange(msg);
    } catch (e) {
      widget.onStatusChange('Error getting page sizes: $e');
    }
  }

  Future<void> _getCountAndMetadata() async {
    final PlatformFile? pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (pickedFile?.path == null) return;

    widget.onStatusChange('Reading page count & metadata...');
    try {
      final count = await PdfUtils.getPageCount(pickedFile!.path!);
      final info = await PdfUtils.getDocInfo(pickedFile.path!);
      widget.onStatusChange(
        'Pages: $count\n'
        'Title: ${info["title"] ?? "-"}\n'
        'Author: ${info["author"] ?? "-"}\n'
        'Producer: ${info["producer"] ?? "-"}',
      );
    } catch (e) {
      widget.onStatusChange('Error getting doc info: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildFeatureCard(
          title: 'Check Validity & Security',
          description: 'Analyze PDF structure and security permissions.',
          icon: Icons.security,
          onPressed: _checkValidity,
          color: Colors.indigo.shade50,
        ),
        const SizedBox(height: 10),
        _buildFeatureCard(
          title: 'Get Page Sizes',
          description: 'Retrieve dimensions of all pages in the PDF.',
          icon: Icons.photo_size_select_actual,
          onPressed: _getPageSizes,
          color: Colors.teal.shade50,
        ),
        const SizedBox(height: 10),
        _buildFeatureCard(
          title: 'Page Count & Metadata',
          description: 'Read total page count, title, author, and producer.',
          icon: Icons.info_outline_rounded,
          onPressed: _getCountAndMetadata,
          color: Colors.blueGrey.shade50,
        ),
      ],
    );
  }

  Widget _buildFeatureCard({
    required String title,
    required String description,
    required IconData icon,
    required VoidCallback onPressed,
    required Color color,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      color: color,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Icon(icon, size: 40, color: Colors.indigo.shade700),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(description, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
