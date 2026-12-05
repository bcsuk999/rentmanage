import 'package:flutter/material.dart';

/// Full-screen viewer for a member's uploaded documents (Aadhaar front/back).
/// Opened from the member details page with a single "View documents" button
/// once both sides have been uploaded.
class MemberDocumentGalleryPage extends StatefulWidget {
  const MemberDocumentGalleryPage({
    super.key,
    required this.urls,
    required this.titles,
  });

  final List<String> urls;
  final List<String> titles;

  @override
  State<MemberDocumentGalleryPage> createState() =>
      _MemberDocumentGalleryPageState();
}

class _MemberDocumentGalleryPageState extends State<MemberDocumentGalleryPage> {
  PageController? _controller;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.urls.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.titles[_index]),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: count,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) => InteractiveViewer(
                minScale: 0.8,
                maxScale: 5,
                child: Image.network(
                  widget.urls[index],
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    final total = progress.expectedTotalBytes;
                    final value = total == null
                        ? null
                        : progress.cumulativeBytesLoaded / total;
                    return SizedBox(
                      height: 42,
                      width: 42,
                      child: CircularProgressIndicator(value: value),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white70,
                          size: 42,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'This image link has expired. Go back and reopen the member to refresh it.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Pinch to zoom',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
