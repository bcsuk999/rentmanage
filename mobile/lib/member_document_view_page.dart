import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app_theme.dart';
import 'member_document_download.dart';
import 'motion.dart';
import 'widgets.dart';

/// Full-page viewer for a member's uploaded Aadhaar documents. Shows both
/// sides and lets the owner download each image.
class MemberDocumentViewPage extends StatefulWidget {
  const MemberDocumentViewPage({
    super.key,
    required this.memberName,
    this.frontUrl,
    this.backUrl,
  });

  final String memberName;
  final String? frontUrl;
  final String? backUrl;

  @override
  State<MemberDocumentViewPage> createState() =>
      _MemberDocumentViewPageState();
}

class _MemberDocumentViewPageState extends State<MemberDocumentViewPage> {
  /// Sides currently being fetched and handed to the platform saver.
  final Set<String> _downloading = {};

  String get _safeName {
    final cleaned = widget.memberName
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    return cleaned.isEmpty ? 'member' : cleaned;
  }

  /// Signed URLs are public for their short lifetime, so the bytes can be
  /// fetched directly and then saved by the platform helper.
  Future<void> _download(String url, String side) async {
    if (_downloading.contains(side)) return;
    setState(() => _downloading.add(side));
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200) {
        throw Exception('Download failed (${response.statusCode})');
      }
      await downloadMemberDocument(
        response.bodyBytes,
        '${_safeName}_aadhaar_$side.webp',
      );
      if (mounted) toastOk(context, 'Aadhaar $side image saved.');
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not download the image. The link may have expired; go back and reopen the member.',
        );
      }
    } finally {
      if (mounted) setState(() => _downloading.remove(side));
    }
  }

  void _openFullScreen(String url, String title) {
    Navigator.of(
      context,
    ).push(smoothRoute(_FullScreenDocument(imageUrl: url, title: title)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Member documents',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _documentCard(
            title: 'Aadhaar front',
            side: 'front',
            url: widget.frontUrl,
          ),
          const SizedBox(height: 12),
          _documentCard(
            title: 'Aadhaar back',
            side: 'back',
            url: widget.backUrl,
          ),
        ],
      ),
    );
  }

  Widget _imageBox({required Widget child}) {
    return Container(
      height: 180,
      width: double.infinity,
      color: AppColors.neutralChip,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: child,
    );
  }

  Widget _documentCard({
    required String title,
    required String side,
    required String? url,
  }) {
    final theme = Theme.of(context);
    final busy = _downloading.contains(side);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (url != null)
                  TextButton.icon(
                    onPressed: busy ? null : () => _download(url, side),
                    icon: busy
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_outlined, size: 18),
                    label: Text(busy ? 'Saving…' : 'Download'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: url == null
                  ? _imageBox(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.badge_outlined,
                            color: AppColors.secondaryText,
                            size: 26,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Not uploaded',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                              fontSize: 9.5,
                            ),
                          ),
                        ],
                      ),
                    )
                  : InkWell(
                      onTap: () => _openFullScreen(url, title),
                      // Natural aspect ratio: the whole document is shown,
                      // never cropped or zoomed to fill a fixed box.
                      child: Image.network(
                        url,
                        width: double.infinity,
                        fit: BoxFit.fitWidth,
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return _imageBox(
                            child: const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            ),
                          );
                        },
                        errorBuilder: (_, _, _) => _imageBox(
                          child: Text(
                            'Could not load this image. The link may have expired; go back and reopen the member.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Black full-screen viewer for one document image. The image is shown whole
/// (no cropping) at its natural aspect ratio.
class _FullScreenDocument extends StatelessWidget {
  const _FullScreenDocument({required this.imageUrl, required this.title});

  final String imageUrl;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(title),
      ),
      body: Center(
        child: Image.network(
          imageUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const SizedBox(
              height: 42,
              width: 42,
              child: CircularProgressIndicator(),
            );
          },
          errorBuilder: (context, error, stackTrace) => const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This image link has expired. Go back and reopen the member to refresh it.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }
}
