import 'package:flutter/material.dart';

import '../../data/investment.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../leads/lead_detail_screen.dart';
import 'investment_screen.dart';

/// The ERP investment calculator (investment_calculator module): projects and
/// unit types, the investment potential over 3, 5, 7 or 10 years and a
/// payment plan, all computed by Odoo like on the website. The app adds the
/// plan's value today at the Central Bank rate (the ERP NPV formula), and
/// saves the result as an investment request with its lead.
class ProjectCalculatorScreen extends StatefulWidget {
  const ProjectCalculatorScreen({super.key});

  @override
  State<ProjectCalculatorScreen> createState() =>
      _ProjectCalculatorScreenState();
}

class _ProjectCalculatorScreenState extends State<ProjectCalculatorScreen> {
  static const _horizons = [3, 5, 7, 10];
  static const _frequencies = [1, 3, 6, 12];

  late final Future<(List<InvestmentProject>?, double?)> _setup = () async {
    final backend = backendOf(context);
    final projects = await backend.investmentProjects();
    double? rate;
    try {
      rate = await backend.discountRate();
    } catch (_) {
      // the value today is shown only with a rate
    }
    return (projects, rate);
  }();

  int? _projectId;
  int? _unitTypeId;
  int _horizon = 5;
  double _downPercent = 20;
  int _years = 5;
  int _frequency = 3;
  Future<InvestmentPotential>? _potential;
  Future<InvestmentPlanPreview>? _plan;

  void _calculate() {
    final project = _projectId;
    final type = _unitTypeId;
    if (project == null || type == null) return;
    final backend = backendOf(context);
    if (_years > _horizon) _years = _horizon;
    setState(() {
      _potential = backend.investmentPotential(project, type, _horizon);
      _plan = backend.investmentPlan(
        project,
        type,
        _horizon,
        downPaymentPercent: _downPercent,
        durationYears: _years,
        frequencyMonths: _frequency,
      );
    });
  }

  void _replan() {
    final project = _projectId;
    final type = _unitTypeId;
    if (project == null || type == null) return;
    setState(() {
      _plan = backendOf(context).investmentPlan(
        project,
        type,
        _horizon,
        downPaymentPercent: _downPercent,
        durationYears: _years,
        frequencyMonths: _frequency,
      );
    });
  }

  Future<void> _save() async {
    final input = await showModalBottomSheet<InvestmentRequestInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _RequestSheet(
        build: (name, phone, email) => InvestmentRequestInput(
          contactName: name,
          phone: phone,
          email: email,
          projectId: _projectId!,
          unitTypeId: _unitTypeId!,
          horizon: _horizon,
          downPaymentPercent: _downPercent,
          durationYears: _years,
          frequencyMonths: _frequency,
        ),
      ),
    );
    if (input == null || !mounted) return;
    final backend = backendOf(context);
    int? leadId;
    final ok = await runAction(
      context,
      () async => leadId = await backend.createInvestmentRequest(input),
      success: tr('Investment request saved with its lead'),
    );
    if (ok && leadId != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => LeadDetailScreen(leadId: leadId!)),
      );
    }
  }

  String _frequencyLabel(int months) => switch (months) {
    1 => tr('Monthly'),
    3 => tr('Quarterly'),
    6 => tr('Every 6 months'),
    _ => tr('Yearly'),
  };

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
      body: AsyncBody<(List<InvestmentProject>?, double?)>(
        future: _setup,
        builder: (context, setup) {
          final (projects, rate) = setup;
          if (projects == null || projects.isEmpty) {
            return EmptyState(
              icon: Icons.calculate_outlined,
              title: projects == null
                  ? tr('The investment calculator is not available')
                  : tr('No project in the investment calculator'),
              message: tr(
                'It needs the Investment Calculator module and its rights in Odoo. You can still calculate a unit.',
              ),
              action: FilledButton(
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const InvestmentScreen()),
                ),
                child: Text(tr('Calculate a unit')),
              ),
            );
          }
          final project = projects.firstWhere(
            (p) => p.id == _projectId,
            orElse: () => projects.first,
          );
          if (_projectId == null) {
            _projectId = project.id;
            _unitTypeId = project.unitTypes.firstOrNull?.id;
            WidgetsBinding.instance.addPostFrameCallback((_) => _calculate());
          }
          final content = ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              SectionCard(
                title: tr('Project'),
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: project.id,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Project')),
                    items: [
                      for (final p in projects)
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (id) {
                      final chosen = projects.firstWhere((p) => p.id == id);
                      _projectId = chosen.id;
                      _unitTypeId = chosen.unitTypes.firstOrNull?.id;
                      _calculate();
                    },
                  ),
                  if (project.location?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 6),
                    Text(
                      project.location!,
                      style: AppText.body(12, color: AppColors.muted),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FieldLabel(tr('Unit type')),
                  for (final type in project.unitTypes)
                    _UnitTypeTile(
                      type: type,
                      selected: type.id == _unitTypeId,
                      onTap: () {
                        _unitTypeId = type.id;
                        _calculate();
                      },
                    ),
                  const SizedBox(height: 8),
                  FieldLabel(tr('Investment horizon')),
                  Row(
                    children: [
                      for (final years in _horizons) ...[
                        Expanded(
                          child: Pill(
                            label: tr('{count} years', {'count': years}),
                            selected: _horizon == years,
                            onTap: () {
                              _horizon = years;
                              _calculate();
                            },
                          ),
                        ),
                        if (years != _horizons.last) const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_potential != null)
                AsyncBody<InvestmentPotential>(
                  future: _potential,
                  onRetry: _calculate,
                  builder: (context, p) => _PotentialCard(potential: p),
                ),
              const SizedBox(height: 12),
              SectionCard(
                title: tr('Payment plan'),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<double>(
                          initialValue: _downPercent,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('Down payment'),
                          ),
                          items: [
                            for (final percent in const [
                              0.0,
                              5.0,
                              10.0,
                              15.0,
                              20.0,
                              25.0,
                              30.0,
                              40.0,
                              50.0,
                              100.0,
                            ])
                              DropdownMenuItem(
                                value: percent,
                                child: Text('${percent.toStringAsFixed(0)}%'),
                              ),
                          ],
                          onChanged: (value) {
                            _downPercent = value ?? _downPercent;
                            _replan();
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('years-$_horizon'),
                          initialValue: _years.clamp(1, _horizon),
                          isExpanded: true,
                          decoration: InputDecoration(labelText: tr('Over')),
                          items: [
                            for (var y = 1; y <= _horizon; y++)
                              DropdownMenuItem(
                                value: y,
                                child: Text(
                                  y == 1
                                      ? tr('1 year')
                                      : tr('{count} years', {'count': y}),
                                ),
                              ),
                          ],
                          onChanged: (value) {
                            _years = value ?? _years;
                            _replan();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final months in _frequencies)
                        Pill(
                          label: _frequencyLabel(months),
                          soft: true,
                          selected: _frequency == months,
                          onTap: () {
                            _frequency = months;
                            _replan();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_plan != null)
                    AsyncBody<InvestmentPlanPreview>(
                      future: _plan,
                      onRetry: _replan,
                      builder: (context, plan) =>
                          _PlanSummary(plan: plan, rate: rate),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Saved in Odoo with a new lead for the client, like the website calculator.',
                ),
                style: AppText.body(12, color: AppColors.muted),
              ),
            ],
          );
          // the main action stays visible under the results
          return Column(
            children: [
              Expanded(child: content),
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
                child: FilledButton.icon(
                  icon: const Icon(Icons.save_alt_rounded),
                  onPressed: _unitTypeId == null ? null : _save,
                  label: Text(tr('Save as investment request')),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _UnitTypeTile extends StatelessWidget {
  const _UnitTypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final InvestmentUnitType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final area = type.minArea == type.maxArea
        ? '${type.minArea.round()} m²'
        : '${type.minArea.round()}–${type.maxArea.round()} m²';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.goldSoft : AppColors.cream,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? AppColors.gold : AppColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.label,
                        style: AppText.body(15, weight: FontWeight.w600),
                      ),
                      Text(
                        '$area · ${tr('{count} available', {'count': type.count})}',
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatMillions(type.averagePrice),
                  style: AppText.display(16, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PotentialCard extends StatelessWidget {
  const _PotentialCard({required this.potential});

  final InvestmentPotential potential;

  @override
  Widget build(BuildContext context) {
    final p = potential;
    String percent(double value) => '${value.toStringAsFixed(1)}%';
    return SectionCard(
      title: tr('Investment potential · {years} years', {'years': p.horizon}),
      children: [
        Row(
          children: [
            Expanded(
              child: _Big(tr('Total return'), formatMillions(p.totalReturn)),
            ),
            Expanded(child: _Big(tr('Return'), percent(p.holdingRoi))),
            Expanded(child: _Big(tr('Per year'), percent(p.annualReturn))),
          ],
        ),
        const SizedBox(height: 12),
        InfoRow(tr('Average price'), formatAmount(p.averagePrice, p.currency)),
        InfoRow(
          tr('Value after {years} years', {'years': p.horizon}),
          formatAmount(p.projectedValue, p.currency),
        ),
        InfoRow(
          tr('Capital appreciation'),
          '${formatAmount(p.capitalAppreciation, p.currency)} · ${percent(p.appreciationRate)} ${tr('per year')}',
        ),
        InfoRow(
          tr('Rent collected'),
          formatAmount(p.cumulativeRent, p.currency),
        ),
        InfoRow(
          tr('Rental yield'),
          '${percent(p.grossYield)} ${tr('gross')} · ${percent(p.netYield)} ${tr('net')}',
        ),
        InfoRow(
          tr('Delivery / rent starts'),
          tr('month {delivery} / month {rent}', {
            'delivery': p.deliveryMonths,
            'rent': p.rentalStartMonths,
          }),
          last: true,
        ),
      ],
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppText.body(12, color: AppColors.muted)),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value,
          style: AppText.display(
            20,
            color: AppColors.green,
            weight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

class _PlanSummary extends StatefulWidget {
  const _PlanSummary({required this.plan, required this.rate});

  final InvestmentPlanPreview plan;
  final double? rate;

  @override
  State<_PlanSummary> createState() => _PlanSummaryState();
}

class _PlanSummaryState extends State<_PlanSummary> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final rate = widget.rate;
    final today = DateTime.now();
    final total = plan.lines.fold<double>(0, (s, l) => s + l.amount);
    final valueToday = rate == null
        ? null
        : plan.lines.fold<double>(
            0,
            (s, l) =>
                s + presentValueOf(l.amount, l.date ?? today, today, rate),
          );
    final installments = plan.lines.where(
      (l) => l.kind == InstallmentKind.installment,
    );
    final shown = _all ? plan.lines : plan.lines.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoRow(tr('Down payment'), formatAmount(plan.downPayment, null)),
        InfoRow(
          tr('Installments'),
          installments.isEmpty
              ? '-'
              : '${plan.installmentCount} × ${formatAmount(installments.first.amount, null)}',
        ),
        if (valueToday != null)
          InfoRow(
            tr('Value today at {rate}%', {'rate': rate!.toStringAsFixed(2)}),
            '${formatAmount(valueToday, null)} · ${((total - valueToday) / (total == 0 ? 1 : total) * 100).toStringAsFixed(1)}% ${tr('financing discount')}',
          ),
        const SizedBox(height: 6),
        for (final line in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(line.name),
                    style: AppText.body(13, color: AppColors.muted),
                  ),
                ),
                Text(
                  line.date == null ? '-' : formatShortDay(line.date),
                  style: AppText.body(12, color: AppColors.muted),
                ),
                const SizedBox(width: 12),
                Text(
                  formatAmount(line.amount, null),
                  style: AppText.body(13, weight: FontWeight.w500),
                ),
              ],
            ),
          ),
        if (plan.lines.length > 4)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(
              _all
                  ? tr('Show less')
                  : tr('Show all {count}', {'count': plan.lines.length}),
            ),
          ),
      ],
    );
  }
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.build});

  final InvestmentRequestInput Function(String name, String phone, String email)
  build;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    // the same rules as Odoo (create_investment_request)
    if (name.isEmpty) {
      setState(() => _error = tr('Customer name is required.'));
      return;
    }
    if (phone.isEmpty && email.isEmpty) {
      setState(() => _error = tr('Enter a phone number or an email address.'));
      return;
    }
    Navigator.pop(context, widget.build(name, phone, email));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: tr('Save as investment request'),
                subtitle: tr('A lead is created for the client.'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: tr('Customer name'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: tr('Mobile'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: tr('E-mail'),
                  fillColor: AppColors.surface,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: AppText.body(13, color: AppColors.red)),
              ],
              const SizedBox(height: 16),
              FilledButton(onPressed: _submit, child: Text(tr('Save'))),
            ],
          ),
        ),
      ),
    );
  }
}
