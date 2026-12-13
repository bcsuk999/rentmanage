import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'api.dart';
import 'export_download_io.dart' if (dart.library.html) 'export_download_web.dart';
import 'export_service.dart';
import 'status_colors.dart';

/// File name for a member details PDF: the member's name plus a timestamp.
String memberExportFileName(MemberProfile profile) {
  final safe = profile.name
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  final stamp =
      '${now.year}${two(now.month)}${two(now.day)}_'
      '${two(now.hour)}${two(now.minute)}';
  return 'member_${safe.isEmpty ? profile.id : safe}_$stamp.pdf';
}

/// Builds the member details PDF and hands it to the platform saver. The file
/// always contains the profile facts, the Aadhaar card images and the profile
/// photo when they exist; [payments] adds the payment records table.
Future<void> exportMemberDetailsPdf(
  MemberProfile profile, {
  ExportTable? payments,
}) async {
  final bytes = await buildMemberDetailsPdf(profile, payments: payments);
  await downloadFile(
    bytes: bytes,
    fileName: memberExportFileName(profile),
    mimeType: 'application/pdf',
    subject: '${profile.name} · Member details',
  );
}

/// Generates the member details PDF without touching the filesystem.
Future<Uint8List> buildMemberDetailsPdf(
  MemberProfile profile, {
  ExportTable? payments,
}) async {
  pw.Font font;
  bool rupeeFont;
  try {
    final fontData = await rootBundle.load('assets/fonts/Lato-Regular.ttf');
    font = pw.Font.ttf(fontData);
    rupeeFont = true;
  } catch (_) {
    font = pw.Font.helvetica();
    rupeeFont = false;
  }

  // Signed URLs live only for a short while, so fetch each image once. A
  // missing or expired image must not stop the rest of the document.
  final avatar = await _fetchImage(profile.avatarUrl);
  final aadhaarFront = await _fetchImage(profile.aadhaarFrontUrl);
  final aadhaarBack = await _fetchImage(profile.aadhaarBackUrl);

  String money(double value) =>
      rupeeFont ? inr(value) : 'Rs. ${value.round()}';

  const purple = PdfColor.fromInt(0xFF635BDB);
  const deepPurple = PdfColor.fromInt(0xFF3F35A8);
  const line = PdfColor.fromInt(0xFFD9DEE8);
  const soft = PdfColor.fromInt(0xFFF1F3F5);
  const muted = PdfColor.fromInt(0xFF64748B);
  const green = PdfColor.fromInt(0xFF15803D);
  const red = PdfColor.fromInt(0xFFDC2626);
  const amber = PdfColor.fromInt(0xFFD97706);

  final small = pw.TextStyle(font: font, fontSize: 8, color: muted);
  final bold = pw.TextStyle(
    font: font,
    fontSize: 9,
    fontWeight: pw.FontWeight.bold,
  );

  pw.Widget sectionTitle(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
    child: pw.Text(
      title.toUpperCase(),
      style: pw.TextStyle(
        font: font,
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: deepPurple,
        letterSpacing: 0.8,
      ),
    ),
  );

  final active = profile.isActive;
  final period = profile.current;
  final generated = DateTime.now();

  final details = <(String, String)>[
    ('Name', profile.name),
    ('Mobile', profile.mobile.isEmpty ? 'Not saved' : '+91 ${profile.mobile}'),
    ('Parent name', profile.parentName.isEmpty ? 'Not saved' : profile.parentName),
    (
      'Parent mobile',
      profile.parentMobile.isEmpty ? 'Not saved' : '+91 ${profile.parentMobile}',
    ),
    ('Aadhaar no', profile.aadhaar.isEmpty ? 'Not saved' : profile.aadhaar),
    ('Room', profile.roomNumber.isEmpty ? 'Not assigned' : profile.roomNumber),
    ('Status', active ? 'Active' : 'Vacated'),
    (
      'Joined on',
      profile.joiningDate == null
          ? 'Not saved'
          : fmtDateIso(profile.joiningDate!.toIso8601String()),
    ),
    if (!active)
      (
        'Vacate on',
        profile.vacatingDate == null
            ? 'Not saved'
            : fmtDateIso(profile.vacatingDate!.toIso8601String()),
      ),
    ('Rent amount', '${money(profile.monthlyRent)} / month'),
    (
      active ? 'Current rent period' : 'Last rent period',
      period == null
          ? 'No period yet'
          : '${fmtDateIso(period.startIso)} – ${fmtDateIso(period.endIso)}',
    ),
  ];

  final moneyCards = active
      ? <(String, String, PdfColor)>[
          ('Due', money(profile.due), profile.due > 0 ? amber : green),
          ('Overdue', money(profile.overdue), profile.overdue > 0 ? red : green),
          (
            'Total due',
            money(profile.totalDue),
            profile.totalDue > 0 ? red : green,
          ),
        ]
      : <(String, String, PdfColor)>[
          ('Total billed', money(profile.totalBilled), muted),
          ('Total collected', money(profile.totalCollected), green),
          (
            'Waived',
            money(profile.waivedAmount),
            profile.waivedAmount > 0 ? amber : muted,
          ),
          (
            'Still to collect',
            money(profile.outstanding),
            profile.outstanding > 0 ? red : green,
          ),
        ];

  pw.Widget detailRow(List<(String, String)> pairs, {required bool striped}) {
    return pw.Row(
      children: [
        for (var i = 0; i < 2; i++)
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              decoration: pw.BoxDecoration(
                color: striped ? soft : null,
                border: const pw.Border(
                  bottom: pw.BorderSide(color: line, width: 0.5),
                ),
              ),
              child: i < pairs.length
                  ? pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.SizedBox(
                          width: 78,
                          child: pw.Text(
                            pairs[i].$1,
                            style: small,
                          ),
                        ),
                        pw.Expanded(
                          child: pw.Text(pairs[i].$2, style: bold),
                        ),
                      ],
                    )
                  : pw.SizedBox(),
            ),
          ),
      ],
    );
  }

  final detailRows = <pw.Widget>[];
  for (var i = 0; i < details.length; i += 2) {
    detailRows.add(
      detailRow(
        details.sublist(i, i + 2 > details.length ? details.length : i + 2),
        striped: (i ~/ 2).isOdd,
      ),
    );
  }

  pw.Widget imageBlock(String title, pw.MemoryImage? image) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: bold),
          pw.SizedBox(height: 4),
          pw.Container(
            width: double.infinity,
            height: 150,
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
              color: soft,
              border: pw.Border.all(color: line, width: 0.5),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            alignment: pw.Alignment.center,
            child: image == null
                ? pw.Text('Not uploaded', style: small)
                : pw.Image(image, fit: pw.BoxFit.contain),
          ),
        ],
      ),
    );
  }

  final logo = await loadReportLogo();

  final pdf = pw.Document();
  // One portrait flow for every page so payment records continue after the
  // member details (a new page is added only when needed).
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      maxPages: 200,
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Generated on ${fmtDateMedium(generated)}', style: small),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: small,
          ),
        ],
      ),
      build: (context) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: const pw.BoxDecoration(color: purple),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'Member Details',
                style: pw.TextStyle(
                  font: font,
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
              ),
              if (logo != null)
                pw.Container(
                  width: 34,
                  height: 34,
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  padding: const pw.EdgeInsets.all(3),
                  child: pw.Image(logo, fit: pw.BoxFit.contain),
                )
              else
                pw.SizedBox(width: 34, height: 34),
            ],
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          'Generated: ${fmtDateMedium(generated)} · '
          '${generated.hour.toString().padLeft(2, '0')}:'
          '${generated.minute.toString().padLeft(2, '0')}',
          style: small,
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Square member photo anchored to the top-left of the page.
            pw.Container(
              width: 64,
              height: 64,
              margin: const pw.EdgeInsets.only(right: 12),
              decoration: pw.BoxDecoration(
                color: soft,
                border: pw.Border.all(color: line, width: 0.5),
              ),
              alignment: pw.Alignment.center,
              child: avatar == null
                  ? pw.Text(
                      _initials(profile.name),
                      style: pw.TextStyle(
                        font: font,
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                        color: deepPurple,
                      ),
                    )
                  : pw.Image(avatar, fit: pw.BoxFit.cover),
            ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    profile.name,
                    style: pw.TextStyle(
                      font: font,
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Room ${profile.roomNumber.isEmpty ? 'Not assigned' : profile.roomNumber}'
                    ' · ${active ? 'Active member' : 'Vacated member'}',
                    style: small,
                  ),
                ],
              ),
            ),
          ],
        ),
        sectionTitle('Personal details'),
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: line, width: 0.5),
              left: pw.BorderSide(color: line, width: 0.5),
              right: pw.BorderSide(color: line, width: 0.5),
            ),
          ),
          child: pw.Column(children: detailRows),
        ),
        if (profile.notes.trim().isNotEmpty) ...[
          sectionTitle('Remarks'),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: soft,
              borderRadius: pw.BorderRadius.circular(4),
              border: pw.Border.all(color: line, width: 0.5),
            ),
            child: pw.Text(
              profile.notes.trim(),
              style: pw.TextStyle(font: font, fontSize: 9),
            ),
          ),
        ],
        sectionTitle('Rent summary'),
        pw.Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final card in moneyCards)
              pw.Container(
                width: 160,
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: pw.BoxDecoration(
                  color: soft,
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: line, width: 0.5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(card.$1, style: small),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      card.$2,
                      style: pw.TextStyle(
                        font: font,
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: card.$3,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        sectionTitle('Aadhaar card'),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: imageBlock('Aadhaar front', aadhaarFront)),
            pw.SizedBox(width: 10),
            pw.Expanded(child: imageBlock('Aadhaar back', aadhaarBack)),
          ],
        ),
        // Payment records continue the sheet under a quiet divider and a
        // small gray label instead of a second report header.
        pw.SizedBox(height: 14),
        pw.Container(height: 0.5, color: line),
        pw.SizedBox(height: 6),
        if (payments != null && payments.rows.isNotEmpty) ...[
          pw.Text('Payment records', style: small),
          pw.SizedBox(height: 6),
          pdfReportTable(
            payments,
            font: font,
            cellStyle: small,
            moneyText: (raw) =>
                money(double.tryParse(raw.replaceAll(',', '')) ?? 0),
          ),
        ] else
          pw.Text(
            payments == null
                ? 'Payment records could not be loaded.'
                : 'No payments recorded yet.',
            style: small,
          ),
      ],
    ),
  );
  return pdf.save();
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  final first = parts.first[0];
  final last = parts.length > 1 ? parts.last[0] : '';
  return '$first$last'.toUpperCase();
}

/// Fetches one image URL for embedding. Returns null when the URL is missing,
/// expired or not an image, so the PDF can still be built without it.
Future<pw.MemoryImage?> _fetchImage(String? url) async {
  if (url == null || url.isEmpty) return null;
  try {
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    return pw.MemoryImage(response.bodyBytes);
  } catch (_) {
    return null;
  }
}
