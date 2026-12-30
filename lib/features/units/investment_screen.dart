import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/investment.dart';
import '../../data/models.dart';
import '../../data/payment_schedule.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Investment calculator: the value today of a payment plan (the ERP's NPV
/// formula with the Central Bank rate of Odoo) and the return of buying the
/// unit, renting it from delivery and selling it after some years.
class InvestmentScreen extends StatefulWidget {
  const InvestmentScreen({super.key, this.price, this.unitCode, this.planId});

  final double? price;
  final String? unitCode;
  final int? planId;

  @override
  State<InvestmentScreen> createState() => _InvestmentScreenState();
}

class _InvestmentScreenState extends State<InvestmentScreen> {
  late final Future<(List<PaymentPlan>, double?)> _data = () async {
    final backend = backendOf(context);
    final plans = await backend.paymentPlans();
    double? rate;
    try {
      rate = await backend.discountRate();
    } catch (_) {
      // the rate is a default; the user can type it
    }
    return (plans, rate);
  }();

  late final _price = TextEditingController(
    text: widget.price == null ? '' : widget.price!.round().toString(),
  );
  final _rate = TextEditingController();
  final _growth = TextEditingController(text: '10');
  final _yield = TextEditingController(text: '6');
  int? _planId;
  int _deliveryYears = 3;
  int _holdYears = 5;
  bool _rateFilled = false;

  @override
  void initState() {
    super.initState();
    _planId = widget.planId;
  }

  @override
  void dispose() {
    for (final c in [_price, _rate, _growth, _yield]) {
      c.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Investment calculator')),
        leading: IconButton(
          tooltip: tr('Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: AsyncBody<(List<PaymentPlan>, double?)>(
        future: _data,
        builder: (context, data) {
          final (plans, odooRate) = data;
          if (!_rateFilled) {
            _rateFilled = true;
            _rate.text = odooRate == null ? '' : _trim(odooRate);
          }
          final plan = plans.isEmpty
              ? null
              : plans.firstWhere(
                  (p) => p.id == _planId,
                  orElse: () => plans.first,
                );
          final price = _number(_price);
          final result = plan == null || price <= 0
              ? null
              : calculateInvestment(
                  InvestmentInput(
                    price: price,
                    lines: PaymentSchedule.build(
                      price: price,
                      plan: plan,
                    ).lines,
                    start: DateTime.now(),
                    discountRate: _number(_rate),
                    growthRate: _number(_growth),
                    rentYield: _number(_yield),
                    deliveryYears: _deliveryYears,
                    holdYears: _holdYears,
                  ),
                );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              SectionCard(
                title: widget.unitCode == null
                    ? tr('Unit and plan')
                    : tr('Unit {code}', {'code': widget.unitCode}),
                children: [
                  _NumberField(
                    controller: _price,
                    label: tr('Unit price'),
                    suffix: 'EGP',
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  if (plans.isEmpty)
                    Text(
                      tr('No payment plan in Odoo.'),
                      style: AppText.body(13, color: AppColors.muted),
                    )
                  else
                    DropdownButtonFormField<int>(
                      initialValue: plan!.id,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: tr('Payment plan'),
                      ),
                      items: [
                        for (final p in plans)
                          DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => _planId = value),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: tr('Assumptions'),
                children: [
                  _NumberField(
                    controller: _rate,
                    label: tr('Discount rate (Central Bank)'),
                    suffix: '%',
                    helper: odooRate == null
                        ? tr('Not set in Odoo: type the rate.')
                        : tr('From Odoo: {rate}%', {'rate': _trim(odooRate)}),
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _NumberField(
                          controller: _growth,
                          label: tr('Price growth / year'),
                          suffix: '%',
                          onChanged: () => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _NumberField(
                          controller: _yield,
                          label: tr('Rent / year'),
                          suffix: '%',
                          onChanged: () => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _YearsField(
                          label: tr('Delivery after'),
                          value: _deliveryYears,
                          onChanged: (v) => setState(() => _deliveryYears = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _YearsField(
                          min: 1,
                          label: tr('Sell after'),
                          value: _holdYears,
                          onChanged: (v) => setState(() => _holdYears = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Growth and rent are your assumptions, not Odoo data.'),
                    style: AppText.body(12, color: AppColors.muted),
                  ),
                ],
              ),
              if (result == null) ...[
                const SizedBox(height: 24),
                EmptyState(
                  icon: Icons.calculate_outlined,
                  title: tr('Enter the unit price'),
                  message: tr('Results appear as you type.'),
                ),
              ] else ...[
                const SizedBox(height: 12),
                SectionCard(
                  title: tr('Payment plan value today'),
                  children: [
                    InfoRow(
                      tr('Plan total'),
                      formatAmount(result.nominal, null),
                    ),
                    InfoRow(
                      tr('Value today at {rate}%', {
                        'rate': _trim(_number(_rate)),
                      }),
                      formatAmount(result.presentValue, null),
                    ),
                    InfoRow(
                      tr('Financing discount'),
                      '${formatAmount(result.financingDiscount, null)} · ${result.financingDiscountPercent.toStringAsFixed(1)}%',
                      last: true,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _ResultCard(result: result, holdYears: _holdYears),
                const SizedBox(height: 12),
                SectionCard(
                  title: tr('Year by year'),
                  children: [
                    _YearRow(
                      year: tr('Year'),
                      paid: tr('Paid'),
                      rent: tr('Rent'),
                      value: tr('Unit value'),
                      header: true,
                    ),
                    for (final y in result.years)
                      _YearRow(
                        year: '${y.year}',
                        paid: formatMillions(y.paid),
                        rent: y.rent == 0 ? '-' : formatMillions(y.rent),
                        value: formatMillions(y.value),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _trim(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result, required this.holdYears});

  final InvestmentResult result;
  final int holdYears;

  @override
  Widget build(BuildContext context) {
    final good = result.profit >= 0;
    return SectionCard(
      title: tr('Investment after {years} years', {'years': holdYears}),
      children: [
        Row(
          children: [
            Expanded(
              child: _Kpi(
                label: tr('Profit'),
                value: formatMillions(result.profit),
                color: good ? AppColors.green : AppColors.red,
              ),
            ),
            Expanded(
              child: _Kpi(
                label: tr('Return'),
                value: '${result.roiPercent.toStringAsFixed(0)}%',
                color: good ? AppColors.green : AppColors.red,
              ),
            ),
            Expanded(
              child: _Kpi(
                label: tr('Per year (IRR)'),
                value: result.irrPercent == null
                    ? '-'
                    : '${result.irrPercent!.toStringAsFixed(1)}%',
                color: AppColors.goldText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        InfoRow(
          tr('Paid until the sale'),
          formatAmount(result.paidUntilSale, null),
        ),
        InfoRow(tr('Sale value'), formatAmount(result.saleValue, null)),
        if (result.remainingAtSale > 0)
          InfoRow(
            tr('Still due at the sale'),
            formatAmount(result.remainingAtSale, null),
          ),
        InfoRow(
          tr('Rent collected'),
          formatAmount(result.totalRent, null),
          last: true,
        ),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppText.body(12, color: AppColors.muted)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value,
          style: AppText.display(20, color: color, weight: FontWeight.w600),
        ),
      ),
    ],
  );
}

class _YearRow extends StatelessWidget {
  const _YearRow({
    required this.year,
    required this.paid,
    required this.rent,
    required this.value,
    this.header = false,
  });

  final String year;
  final String paid;
  final String rent;
  final String value;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final style = header
        ? AppText.label()
        : AppText.body(13, weight: FontWeight.w500);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text(year, style: style)),
          Expanded(
            child: Text(paid, style: style, textAlign: TextAlign.end),
          ),
          Expanded(
            child: Text(rent, style: style, textAlign: TextAlign.end),
          ),
          Expanded(
            child: Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.suffix,
    this.helper,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;
  final String? suffix;
  final String? helper;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
    onChanged: (_) => onChanged(),
    decoration: InputDecoration(
      labelText: label,
      suffixText: suffix,
      helperText: helper,
    ),
  );
}

class _YearsField extends StatelessWidget {
  const _YearsField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
  });

  final int min;
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (var years = min; years <= 15; years++)
        DropdownMenuItem(
          value: years,
          child: Text(
            years == 1 ? tr('1 year') : tr('{count} years', {'count': years}),
          ),
        ),
    ],
    onChanged: (v) => onChanged(v ?? value),
  );
}
