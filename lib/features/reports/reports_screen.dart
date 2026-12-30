import 'package:flutter/material.dart';

import '../../data/crm_backend.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Sales reports: pipeline, activities, lead sources, team and unit availability.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportPeriod _period = ReportPeriod.month;
  LeadScope _scope = LeadScope.mine;
  late Future<ReportData> _data;

  @override
  void initState() {
    super.initState();
    _data = backendOf(context).reports(period: _period, scope: _scope);
  }

  Future<void> _reload() async {
    setState(() {
      _data = backendOf(context).reports(period: _period, scope: _scope);
    });
    await _data.catchError((_) => const ReportData());
  }

  void _set({ReportPeriod? period, LeadScope? scope}) {
    _period = period ?? _period;
    _scope = scope ?? _scope;
    _reload();
  }

  String _periodLabel(ReportPeriod period) => switch (period) {
    ReportPeriod.month => tr('This month'),
    ReportPeriod.last30 => tr('Last 30 days'),
    ReportPeriod.year => tr('This year'),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Reports'))),
      body: RefreshIndicator(
        color: AppColors.gold,
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Row(
              children: [
                for (final period in ReportPeriod.values) ...[
                  if (period != ReportPeriod.values.first)
                    const SizedBox(width: 8),
                  Expanded(
                    child: Pill(
                      label: _periodLabel(period),
                      selected: _period == period,
                      onTap: () => _set(period: period),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Pill(
                    label: tr('Mine'),
                    soft: true,
                    selected: _scope == LeadScope.mine,
                    onTap: () => _set(scope: LeadScope.mine),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pill(
                    label: tr('Team'),
                    soft: true,
                    selected: _scope == LeadScope.all,
                    onTap: () => _set(scope: LeadScope.all),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            AsyncBody<ReportData>(
              future: _data,
              onRetry: _reload,
              builder: (context, data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _Kpi(
                        label: tr('New leads'),
                        value: data.newLeads,
                        icon: Icons.person_add_alt_1_outlined,
                      ),
                      const SizedBox(width: 10),
                      _Kpi(
                        label: tr('Actions done'),
                        value: data.doneActivities,
                        icon: Icons.task_alt_rounded,
                      ),
                      const SizedBox(width: 10),
                      _Kpi(
                        label: tr('Reservations'),
                        value: data.reservations,
                        icon: Icons.home_work_outlined,
                        dark: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _BarCard(
                    title: tr('Pipeline by stage'),
                    subtitle: tr('Open leads now'),
                    bars: data.pipeline,
                    color: AppColors.espresso,
                  ),
                  const SizedBox(height: 12),
                  _BarCard(
                    title: tr('Actions done by type'),
                    subtitle: _periodLabel(_period),
                    bars: data.activitiesByType,
                    color: AppColors.gold,
                  ),
                  const SizedBox(height: 12),
                  _BarCard(
                    title: tr('New leads by source'),
                    subtitle: _periodLabel(_period),
                    bars: data.leadsBySource,
                    color: AppColors.blue,
                  ),
                  if (_scope == LeadScope.all) ...[
                    const SizedBox(height: 12),
                    _BarCard(
                      title: tr('New leads by salesperson'),
                      subtitle: _periodLabel(_period),
                      bars: data.leadsBySalesperson,
                      color: AppColors.green,
                    ),
                  ],
                  const SizedBox(height: 12),
                  _UnitsCard(bars: data.unitsByStatus),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    required this.icon,
    this.dark = false,
  });

  final String label;
  final int value;
  final IconData icon;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final fg = dark ? AppColors.cream : AppColors.ink;
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: dark ? AppColors.espresso : AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: dark ? AppColors.espresso : AppColors.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 20,
                color: dark ? AppColors.gold : AppColors.goldDark,
              ),
              const SizedBox(height: 8),
              Text(
                '$value',
                style: AppText.display(26, color: fg, weight: FontWeight.w600),
              ),
              Text(
                label,
                maxLines: 2,
                style: AppText.body(
                  12,
                  color: dark ? AppColors.mutedOnDark : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal bars, largest value = full width.
class _BarCard extends StatelessWidget {
  const _BarCard({
    required this.title,
    required this.bars,
    required this.color,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<ReportBar> bars;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final shown = bars.where((b) => b.value > 0).toList();
    final max = shown.fold<int>(0, (m, b) => b.value > m ? b.value : m);
    final total = shown.fold<int>(0, (sum, b) => sum + b.value);
    return SectionCard(
      title: title,
      trailing: Text(
        '$total',
        style: AppText.body(13, weight: FontWeight.w700),
      ),
      children: [
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              subtitle!,
              style: AppText.body(12, color: AppColors.muted),
            ),
          ),
        if (shown.isEmpty)
          Text(
            tr('Nothing yet for this period.'),
            style: AppText.body(13, color: AppColors.muted),
          ),
        for (final bar in shown)
          Semantics(
            label: '${bar.label}: ${bar.value}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          bar.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${bar.value}',
                        style: AppText.body(13, weight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: max == 0 ? 0 : bar.value / max,
                      minHeight: 8,
                      color: color,
                      backgroundColor: AppColors.lineSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _UnitsCard extends StatelessWidget {
  const _UnitsCard({required this.bars});

  final List<ReportBar> bars;

  Color _color(String? key) => unitStatusStyle(unitStatusFrom(key)).$2;

  @override
  Widget build(BuildContext context) {
    final shown = bars.where((b) => b.value > 0).toList();
    final total = shown.fold<int>(0, (sum, b) => sum + b.value);
    return SectionCard(
      title: tr('Unit availability'),
      trailing: Text(
        '$total',
        style: AppText.body(13, weight: FontWeight.w700),
      ),
      children: [
        if (total == 0)
          Text(tr('No units.'), style: AppText.body(13, color: AppColors.muted))
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 16,
              child: Row(
                children: [
                  for (final bar in shown)
                    Expanded(
                      flex: bar.value,
                      child: Container(color: _color(bar.key)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              for (final bar in shown)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: _color(bar.key),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${bar.label} · ${bar.value} (${(100 * bar.value / total).round()}%)',
                      style: AppText.body(12),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}
