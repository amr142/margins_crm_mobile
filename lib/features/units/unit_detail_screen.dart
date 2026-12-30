import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import 'investment_screen.dart';
import '../../data/models.dart';
import '../../data/payment_schedule.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import 'offer_pdf.dart';

class UnitDetailScreen extends StatefulWidget {
  const UnitDetailScreen({super.key, required this.unitId, this.clientName});

  final int unitId;

  /// Pre-filled on the offer when the unit was chosen from a lead.
  final String? clientName;

  @override
  State<UnitDetailScreen> createState() => _UnitDetailScreenState();
}

class _UnitDetailScreenState extends State<UnitDetailScreen> {
  late final Future<Unit> _unit = backendOf(context).unit(widget.unitId);
  late final Future<String?> _diagram = backendOf(context)
      .unitDiagram(widget.unitId);
  late final Future<List<PaymentPlan>> _plans = backendOf(context)
      .paymentPlans();
  int? _planId;
  bool _showAll = false;

  List<PaymentPlan> _plansFor(Unit unit, List<PaymentPlan> plans) => plans
      .where((p) => p.projectId == null || p.projectId == unit.projectId)
      .toList();

  Future<void> _offer(Unit unit, PaymentSchedule schedule) async {
    final backend = backendOf(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _ClientNameDialog(initial: widget.clientName ?? ''),
    );
    if (name == null || !mounted) return;
    final data = OfferData(
      unit: unit,
      schedule: schedule,
      clientName: name.isEmpty ? 'Valued client' : name,
      salesperson: backend.user.name,
    );
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => OfferPreviewScreen(data: data)));
  }

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    return Scaffold(
      body: AsyncBody<Unit>(
        future: _unit,
        builder: (context, unit) {
          final (bg, fg, label) = unitStatusStyle(unit.status);
          return FutureBuilder<List<PaymentPlan>>(
            future: _plans,
            builder: (context, snapshot) {
              final plans = _plansFor(unit, snapshot.data ?? const []);
              final plan = plans.isEmpty
                  ? null
                  : plans.firstWhere(
                      (p) => p.id == _planId,
                      orElse: () => plans.last,
                    );
              final schedule = plan == null || unit.price == null
                  ? null
                  : PaymentSchedule.build(price: unit.price!, plan: plan);
              return Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        Container(
                          height: 260 + MediaQuery.paddingOf(context).top,
                          color: AppColors.espresso,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            MediaQuery.paddingOf(context).top + 8,
                            16,
                            34,
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  RoundIconButton(
                                    icon: Icons.arrow_back_rounded,
                                    tooltip: tr('Back'),
                                    dark: true,
                                    onPressed: () => Navigator.pop(context),
                                  ),
                                  const Spacer(),
                                  StatusBadge(
                                    label,
                                    background: bg,
                                    foreground: fg,
                                  ),
                                  const SizedBox(width: 8),
                                  RoundIconButton(
                                    icon: Icons.calculate_outlined,
                                    tooltip: tr('Investment calculator'),
                                    dark: true,
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => InvestmentScreen(
                                          price: unit.price,
                                          unitCode: unit.code,
                                          planId: plan?.id,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  RoundIconButton(
                                    icon: Icons.share_outlined,
                                    tooltip: tr('Share on WhatsApp'),
                                    dark: true,
                                    onPressed: () => shareOnWhatsApp(
                                      context,
                                      unitSummary(unit, schedule),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Expanded(child: _DiagramView(future: _diagram)),
                            ],
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(0, -22),
                          child: Container(
                            decoration: const BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(24),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _UnitHeader(unit: unit),
                                const SizedBox(height: 18),
                                if (plans.isNotEmpty) ...[
                                  FieldLabel(tr('Payment plan')),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final p in plans)
                                        Pill(
                                          label: p.name,
                                          selected: p.id == plan!.id,
                                          onTap: () => setState(() {
                                            _planId = p.id;
                                            _showAll = false;
                                          }),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                if (schedule != null) ...[
                                  _PlanSummary(schedule: schedule),
                                  const SizedBox(height: 12),
                                  _ScheduleList(
                                    schedule: schedule,
                                    showAll: _showAll,
                                    onShowAll: () =>
                                        setState(() => _showAll = !_showAll),
                                  ),
                                  const SizedBox(height: 12),
                                ] else if (snapshot.connectionState ==
                                    ConnectionState.done)
                                  Text(
                                    unit.price == null
                                        ? 'This unit has no price in Odoo.'
                                        : 'No payment plan in Odoo for this project.',
                                    style: AppText.body(
                                      13,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.goldSoft,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.info_outline_rounded,
                                        color: AppColors.goldText,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'Calculated with the plan\'s rules in Odoo. The quotation in Odoo applies the price list '
                                          'and discounts, sets the exact dates, then goes to Q-validation.',
                                          style: AppText.body(
                                            13,
                                            color: AppColors.goldText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      12 + MediaQuery.paddingOf(context).bottom,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(top: BorderSide(color: AppColors.line)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: OutlinedButton.icon(
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 18,
                            ),
                            onPressed: () => openInOdoo(
                              context,
                              backend,
                              'product.template',
                              unit.id,
                            ),
                            label: Text(tr('Odoo')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 16,
                          child: FilledButton.icon(
                            icon: const Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 18,
                            ),
                            onPressed: schedule == null
                                ? null
                                : () => _offer(unit, schedule),
                            label: Text(tr('Offer PDF')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _UnitHeader extends StatelessWidget {
  const _UnitHeader({required this.unit});

  final Unit unit;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(unit.code, style: AppText.display(26)),
              Text(
                [
                  unit.type,
                  unit.floor,
                  unit.building,
                ].whereType<String>().join(' · '),
                style: AppText.body(13, color: AppColors.muted),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatMillions(unit.price),
              style: AppText.display(22, weight: FontWeight.w600),
            ),
            if (unit.area != null && unit.meterPrice != null)
              Text(
                '${unit.area!.round()} m² × ${formatMoney(unit.meterPrice)}',
                style: AppText.body(12, color: AppColors.muted),
              ),
          ],
        ),
      ],
    );
  }
}

class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.schedule});

  final PaymentSchedule schedule;

  @override
  Widget build(BuildContext context) {
    final regular = schedule.installments;
    final batches = schedule.yearlyBatches;
    return SectionCard(
      children: [
        InfoRow(tr('Down payment'), formatMoney(schedule.downPayment)),
        InfoRow(
          regular.isEmpty
              ? tr('Installments')
              : installmentsLabel(regular.length, schedule.plan.everyMonths),
          regular.isEmpty ? 'None' : formatMoney(regular.last.amount),
        ),
        if (batches.isNotEmpty)
          InfoRow(
            batches.length == 1
                ? tr('1 yearly batch')
                : tr('{count} yearly batches', {'count': batches.length}),
            formatMoney(batches.fold<double>(0, (sum, b) => sum + b.amount)),
          ),
        if (regular.isNotEmpty)
          InfoRow(
            tr('From → to'),
            '${formatDay(regular.first.date)} → ${formatDay(schedule.lastDate)}',
          ),
        if (schedule.maintenance > 0)
          InfoRow(
            tr('Maintenance (at delivery)'),
            formatMoney(schedule.maintenance),
          ),
        InfoRow(
          tr('Total unit price'),
          formatMoney(schedule.unitTotal),
          last: true,
        ),
      ],
    );
  }
}

class _ScheduleList extends StatelessWidget {
  const _ScheduleList({
    required this.schedule,
    required this.showAll,
    required this.onShowAll,
  });

  final PaymentSchedule schedule;
  final bool showAll;
  final VoidCallback onShowAll;

  static const _folded = 6;

  Color _dot(InstallmentKind kind) => switch (kind) {
    InstallmentKind.downPayment => AppColors.gold,
    InstallmentKind.yearlyBatch => AppColors.red,
    InstallmentKind.installment => AppColors.blue,
    InstallmentKind.maintenance => AppColors.green,
  };

  @override
  Widget build(BuildContext context) {
    final lines = schedule.lines;
    final shown = showAll ? lines : lines.take(_folded).toList();
    return SectionCard(
      title: tr('Installments · {count}', {'count': lines.length}),
      children: [
        for (final (index, line) in shown.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              border: index == shown.length - 1 && lines.length <= _folded
                  ? null
                  : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '${index + 1}',
                    style: AppText.body(12, color: AppColors.muted),
                  ),
                ),
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsetsDirectional.only(end: 10),
                  decoration: BoxDecoration(
                    color: _dot(line.kind),
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scheduleLineLabel(line),
                        style: AppText.body(14, weight: FontWeight.w500),
                      ),
                      Text(
                        line.date == null
                            ? tr('At delivery')
                            : formatDay(line.date),
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatMoney(line.amount),
                  style: AppText.body(14, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
        if (lines.length > _folded)
          TextButton(
            onPressed: onShowAll,
            child: Text(
              showAll
                  ? tr('Show less')
                  : tr('Show all {count} payments', {'count': lines.length}),
              style: AppText.body(
                14,
                color: AppColors.goldDark,
                weight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _ClientNameDialog extends StatefulWidget {
  const _ClientNameDialog({required this.initial});

  final String initial;

  @override
  State<_ClientNameDialog> createState() => _ClientNameDialogState();
}

class _ClientNameDialogState extends State<_ClientNameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Offer for'), style: AppText.display(20)),
      content: TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: tr('Client name')),
        onSubmitted: (value) => Navigator.pop(context, value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _name.text.trim()),
          child: Text(
            tr('Create offer'),
            style: AppText.body(
              14,
              color: AppColors.goldDark,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// PDF preview with print and share (WhatsApp, email...).
class OfferPreviewScreen extends StatelessWidget {
  const OfferPreviewScreen({super.key, required this.data});

  final OfferData data;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Offer · {code}', {'code': data.unit.code})),
      ),
      body: PdfPreview(
        build: (_) => buildOfferPdf(data),
        pdfFileName: '${data.reference}.pdf',
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowPrinting: true,
        allowSharing: true,
        loadingWidget: const Center(
          child: CircularProgressIndicator(color: AppColors.gold),
        ),
        actionBarTheme: const PdfActionBarTheme(
          backgroundColor: AppColors.espresso,
          iconColor: AppColors.gold,
        ),
      ),
    );
  }
}

class _DiagramView extends StatelessWidget {
  const _DiagramView({required this.future});

  final Future<String?> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data != null) {
          try {
            return InteractiveViewer(
              child: Image.memory(
                base64Decode(data),
                fit: BoxFit.contain,
                semanticLabel: tr('Unit diagram'),
              ),
            );
          } catch (_) {
            // falls back to the placeholder
          }
        }
        return Container(
          width: 300,
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF6B5446), width: 1.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.space_dashboard_outlined,
                color: AppColors.gold,
                size: 34,
              ),
              const SizedBox(height: 8),
              Text(
                snapshot.connectionState == ConnectionState.waiting
                    ? 'Loading the unit diagram…'
                    : 'No unit diagram in Odoo',
                style: AppText.body(13, color: AppColors.mutedOnDark),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Short text to send a unit to a client (WhatsApp).
String unitSummary(Unit unit, PaymentSchedule? schedule) {
  final lines = <String>[
    tr('Unit {code}', {'code': unit.code}),
    [
      unit.project,
      unit.building,
      unit.floor,
      unit.type,
    ].whereType<String>().join(' · '),
    if (unit.area != null) tr('Area: {area} m²', {'area': unit.area!.round()}),
    if (unit.price != null)
      tr('Price: {price}', {'price': formatMoney(unit.price)}),
  ];
  if (schedule != null) {
    final regular = schedule.installments;
    lines.add(
      tr('Plan {name}: down payment {down}', {
        'name': schedule.plan.name,
        'down': formatMoney(schedule.downPayment),
      }),
    );
    if (regular.isNotEmpty) {
      lines.add(
        tr('{count} installments of {amount}', {
          'count': regular.length,
          'amount': formatMoney(regular.last.amount),
        }),
      );
    }
    if (schedule.maintenance > 0) {
      lines.add(
        tr('Maintenance: {amount}', {
          'amount': formatMoney(schedule.maintenance),
        }),
      );
    }
  }
  lines.add(tr('Prices are subject to the approved quotation.'));
  return lines.where((l) => l.isNotEmpty).join('\n');
}

/// "30 quarterly installments", translated as a whole sentence.
String installmentsLabel(int count, int everyMonths) => switch (everyMonths) {
  1 => tr('{count} monthly installments', {'count': count}),
  3 => tr('{count} quarterly installments', {'count': count}),
  6 => tr('{count} semi-annual installments', {'count': count}),
  12 => tr('{count} yearly installments', {'count': count}),
  _ => tr('{count} installments every {months} months', {
    'count': count,
    'months': everyMonths,
  }),
};

/// Name of a schedule line in the app language (the offer PDF keeps English).
String scheduleLineLabel(InstallmentLine line) {
  final number = RegExp(r'\d+$').firstMatch(line.name)?.group(0) ?? '';
  return switch (line.kind) {
    InstallmentKind.downPayment => tr('Down payment'),
    InstallmentKind.yearlyBatch => tr('Yearly batch {n}', {'n': number}),
    InstallmentKind.installment => tr('Installment {n}', {'n': number}),
    InstallmentKind.maintenance => tr('Maintenance deposit'),
  };
}
