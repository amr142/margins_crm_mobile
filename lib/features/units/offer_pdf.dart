import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../app_info.dart';
import '../../data/models.dart';
import '../../data/payment_schedule.dart';

/// Everything printed on a price offer.
class OfferData {
  OfferData({
    required this.unit,
    required this.schedule,
    required this.clientName,
    required this.salesperson,
    DateTime? date,
    this.validDays = 7,
  }) : date = date ?? DateTime.now();

  final Unit unit;
  final PaymentSchedule schedule;
  final String clientName;
  final String salesperson;
  final DateTime date;
  final int validDays;

  String get reference =>
      'OF-${unit.code}-${DateFormat('yyMMdd').format(date)}';
}

const _espresso = PdfColor.fromInt(0xFF291A16);
const _gold = PdfColor.fromInt(0xFFC6A45A);
const _goldSoft = PdfColor.fromInt(0xFFF3EAD6);
const _cream = PdfColor.fromInt(0xFFF7F3EC);
const _line = PdfColor.fromInt(0xFFE8E0D4);
const _muted = PdfColor.fromInt(0xFF6B5E55);
const _ink = PdfColor.fromInt(0xFF1F1512);

final _money = NumberFormat.decimalPattern('en_US');
String _egp(num value) => 'EGP ${_money.format(value.round())}';
String _day(DateTime? value) =>
    value == null ? 'At delivery' : DateFormat('d MMM yyyy').format(value);

bool _isArabic(String text) => RegExp(r'[؀-ۿ]').hasMatch(text);

/// Builds the offer PDF (A4). Fonts come from Google Fonts (Inter, Noto Sans
/// Arabic for Arabic names); without internet the PDF falls back to built-in fonts.
Future<Uint8List> buildOfferPdf(
  OfferData data, {
  bool downloadFonts = true,
}) async {
  pw.ThemeData theme;
  try {
    if (!downloadFonts) throw StateError('fonts disabled');
    final arabic = await PdfGoogleFonts.notoSansArabicRegular();
    theme = pw.ThemeData.withFont(
      base: await PdfGoogleFonts.interRegular(),
      bold: await PdfGoogleFonts.interSemiBold(),
      fontFallback: [arabic],
    );
  } catch (_) {
    // the built-in PDF fonts cannot draw Arabic
    if (_isArabic(data.clientName) || _isArabic(data.salesperson)) {
      throw Exception(
        'Connect to the internet to create an offer with an Arabic name.',
      );
    }
    theme = pw.ThemeData.base();
  }
  pw.MemoryImage? logo;
  try {
    logo = pw.MemoryImage(
      (await rootBundle.load('assets/images/margins_wordmark_gold.png')).buffer
          .asUint8List(),
    );
  } catch (_) {
    logo = null;
  }

  final unit = data.unit;
  final schedule = data.schedule;
  final plan = schedule.plan;
  final regular = schedule.installments;
  final doc = pw.Document(
    title: 'Price offer ${unit.code}',
    author: data.salesperson,
    creator: appName,
  );

  pw.Widget label(String text) => pw.Text(
    text.toUpperCase(),
    style: pw.TextStyle(fontSize: 7.5, color: _muted, letterSpacing: 0.8),
  );

  pw.Widget fact(String title, String value) => pw.Expanded(
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        label(title),
        pw.SizedBox(height: 3),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
          ),
          textDirection: _isArabic(value)
              ? pw.TextDirection.rtl
              : pw.TextDirection.ltr,
        ),
      ],
    ),
  );

  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 36),
      header: (context) => context.pageNumber == 1
          ? pw.SizedBox()
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text(
                '${data.reference} · ${unit.code} · ${data.clientName}',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
            ),
      footer: (context) => pw.Column(
        children: [
          pw.Divider(color: _line, thickness: 0.6),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  'This offer is for information. Prices, availability and dates are confirmed by the quotation '
                  'approved in Margins\' system.',
                  style: const pw.TextStyle(fontSize: 7, color: _muted),
                ),
              ),
              pw.Text(
                '${context.pageNumber} / ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
            ],
          ),
        ],
      ),
      build: (context) => [
        // header band
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: const pw.BoxDecoration(
            color: _espresso,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logo != null)
                pw.Image(logo, width: 130)
              else
                pw.Text(
                  'MARGINS',
                  style: pw.TextStyle(
                    color: _gold,
                    fontSize: 20,
                    letterSpacing: 4,
                  ),
                ),
              pw.Spacer(),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'PRICE OFFER',
                    style: pw.TextStyle(
                      color: _gold,
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    data.reference,
                    style: const pw.TextStyle(color: _cream, fontSize: 9),
                  ),
                  pw.Text(
                    _day(data.date),
                    style: const pw.TextStyle(color: _cream, fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Row(
          children: [
            fact('Prepared for', data.clientName),
            fact('Prepared by', data.salesperson),
            fact(
              'Valid until',
              _day(data.date.add(Duration(days: data.validDays))),
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        // unit
        pw.Container(
          padding: const pw.EdgeInsets.all(16),
          decoration: pw.BoxDecoration(
            color: _cream,
            border: pw.Border.all(color: _line),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    label('Unit'),
                    pw.Text(
                      unit.code,
                      style: pw.TextStyle(
                        fontSize: 22,
                        fontWeight: pw.FontWeight.bold,
                        color: _ink,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      [
                        unit.project,
                        unit.building,
                        unit.floor,
                        unit.type,
                      ].whereType<String>().join(' · '),
                      style: const pw.TextStyle(fontSize: 9.5, color: _muted),
                    ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  label('Unit price'),
                  pw.Text(
                    _egp(schedule.price),
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: _ink,
                    ),
                  ),
                  if (unit.area != null && unit.meterPrice != null)
                    pw.Text(
                      '${unit.area!.round()} m² × ${_egp(unit.meterPrice!)}',
                      style: const pw.TextStyle(fontSize: 9, color: _muted),
                    ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        // plan summary
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: const pw.BoxDecoration(
            color: _goldSoft,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: pw.Row(
            children: [
              fact('Payment plan', plan.name),
              fact('Down payment', _egp(schedule.downPayment)),
              fact(
                'Installments',
                regular.isEmpty
                    ? 'None'
                    : '${regular.length} × ${_egp(regular.last.amount)} (${plan.frequencyLabel})',
              ),
              if (schedule.maintenance > 0)
                fact('Maintenance', _egp(schedule.maintenance)),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'Payment schedule',
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
          ),
        ),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: ['#', 'Payment', 'Due date', 'Amount'],
          data: [
            for (final (index, line) in schedule.lines.indexed)
              ['${index + 1}', line.name, _day(line.date), _egp(line.amount)],
          ],
          border: null,
          headerStyle: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: _cream,
          ),
          headerDecoration: const pw.BoxDecoration(color: _espresso),
          cellStyle: const pw.TextStyle(fontSize: 8.5, color: _ink),
          cellHeight: 18,
          oddRowDecoration: const pw.BoxDecoration(color: _cream),
          columnWidths: const {
            0: pw.FixedColumnWidth(28),
            1: pw.FlexColumnWidth(3),
            2: pw.FlexColumnWidth(2),
            3: pw.FlexColumnWidth(2),
          },
          cellAlignments: const {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            2: pw.Alignment.centerLeft,
            3: pw.Alignment.centerRight,
          },
          headerAlignments: const {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            2: pw.Alignment.centerLeft,
            3: pw.Alignment.centerRight,
          },
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _espresso, width: 1)),
          ),
          child: pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  schedule.maintenance > 0
                      ? 'Total unit price (maintenance not included)'
                      : 'Total unit price',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Text(
                _egp(schedule.unitTotal),
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}
