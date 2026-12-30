import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/crm_backend.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../shell.dart';
import 'call_log_prompt.dart';
import 'lead_detail_screen.dart';
import 'new_lead_screen.dart';

class LeadsScreen extends StatefulWidget {
  const LeadsScreen({super.key});

  @override
  State<LeadsScreen> createState() => _LeadsScreenState();
}

String leadFilterLabel(LeadFilter filter) => switch (filter) {
  LeadFilter.all => tr('All leads'),
  LeadFilter.followUp => tr('Needs follow-up'),
  LeadFilter.newToday => tr('New today'),
  LeadFilter.duplicates => tr('Duplicates'),
};

String leadSortLabel(LeadSort sort) => switch (sort) {
  LeadSort.recent => tr('Recent activity'),
  LeadSort.oldestContact => tr('Oldest contact first'),
  LeadSort.newest => tr('Newest leads'),
  LeadSort.name => tr('Name A–Z'),
};

class _LeadsScreenState extends State<LeadsScreen> with CallLogPrompt {
  @override
  void onCallLogged() => _reload();

  LeadScope _scope = LeadScope.mine;
  LeadFilter _filter = LeadFilter.all;
  LeadSort _sort = LeadSort.recent;
  int? _stageId;
  String _search = '';
  Timer? _debounce;
  late Future<List<Stage>> _stages;
  late Future<List<LeadSummary>> _leads;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<List<LeadSummary>> _fetch() => backendOf(context).leads(
    stageId: _stageId,
    search: _search,
    scope: _scope,
    filter: _filter,
    sort: _sort,
  );

  void _load() {
    _stages = backendOf(context).stages(scope: _scope);
    _leads = _fetch();
  }

  Future<void> _reload() async {
    setState(_load);
    await _leads.catchError((_) => <LeadSummary>[]);
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _search = value;
      setState(() {
        _leads = _fetch();
      });
    });
  }

  void _setScope(LeadScope scope) {
    if (scope == _scope) return;
    _scope = scope;
    _stageId = null;
    _reload();
  }

  void _pickStage(int? stageId) {
    setState(() {
      _stageId = stageId;
      _leads = _fetch();
    });
  }

  void _apply({LeadFilter? filter, LeadSort? sort}) {
    setState(() {
      _filter = filter ?? _filter;
      _sort = sort ?? _sort;
      _leads = _fetch();
    });
  }

  Future<void> _filters() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SheetHeader(title: tr('Filter & sort')),
                  const SizedBox(height: 16),
                  FieldLabel(tr('Show')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final filter in LeadFilter.values)
                        Pill(
                          label: leadFilterLabel(filter),
                          selected: _filter == filter,
                          onTap: () {
                            _apply(filter: filter);
                            setSheet(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  FieldLabel(tr('Sort by')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sort in LeadSort.values)
                        Pill(
                          label: leadSortLabel(sort),
                          soft: true,
                          selected: _sort == sort,
                          onTap: () {
                            _apply(sort: sort);
                            setSheet(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('Show leads')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _open(LeadSummary lead) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LeadDetailScreen(leadId: lead.id)),
    );
    if (mounted) _reload();
  }

  Future<void> _newLead() async {
    final id = await Navigator.of(context)
        .push<int>(MaterialPageRoute(builder: (_) => const NewLeadScreen()));
    if (!mounted) return;
    _reload();
    if (id != null) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => LeadDetailScreen(leadId: id)));
      if (mounted) _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter != LeadFilter.all || _sort != LeadSort.recent;
    return Scaffold(
      // creating leads needs the create right on leads in Odoo
      floatingActionButton:
          !(context.watch<ShellTabs>().access?.createLead ?? false)
          ? null
          : FloatingActionButton(
              heroTag: 'new-lead',
              tooltip: tr('New lead'),
              backgroundColor: AppColors.gold,
              foregroundColor: AppColors.espresso,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              onPressed: _newLead,
              child: const Icon(Icons.add_rounded, size: 28),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _scope == LeadScope.mine
                          ? tr('My leads')
                          : tr('All leads'),
                      style: AppText.display(26),
                    ),
                  ),
                  Pill(
                    label: tr('Mine'),
                    selected: _scope == LeadScope.mine,
                    onTap: () => _setScope(LeadScope.mine),
                  ),
                  const SizedBox(width: 6),
                  Pill(
                    label: tr('All'),
                    selected: _scope == LeadScope.all,
                    onTap: () => _setScope(LeadScope.all),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: _onSearch,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: tr('Name, phone or email'),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: AppColors.muted,
                        ),
                        fillColor: AppColors.surface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Badge(
                    isLabelVisible: filtered,
                    smallSize: 10,
                    backgroundColor: AppColors.gold,
                    child: IconButton(
                      tooltip: tr('Filter & sort'),
                      onPressed: _filters,
                      icon: const Icon(Icons.tune_rounded),
                      style: IconButton.styleFrom(
                        fixedSize: const Size(48, 48),
                        backgroundColor: filtered
                            ? AppColors.espresso
                            : AppColors.surface,
                        foregroundColor: filtered
                            ? AppColors.gold
                            : AppColors.espresso,
                        side: const BorderSide(color: AppColors.line),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: FutureBuilder<List<Stage>>(
                future: _stages,
                builder: (context, snapshot) {
                  final stages = (snapshot.data ?? const <Stage>[])
                      .where((s) => s.count > 0 || s.id == _stageId)
                      .toList();
                  final total = stages.fold<int>(0, (sum, s) => sum + s.count);
                  return ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Pill(
                        label: tr('All'),
                        trailing: '$total',
                        selected: _stageId == null,
                        onTap: () => _pickStage(null),
                      ),
                      for (final stage in stages) ...[
                        const SizedBox(width: 8),
                        Pill(
                          label: stage.name,
                          trailing: '${stage.count}',
                          selected: _stageId == stage.id,
                          onTap: () => _pickStage(stage.id),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            if (filtered)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_filter != LeadFilter.all)
                      InputChip(
                        label: Text(leadFilterLabel(_filter)),
                        onDeleted: () => _apply(filter: LeadFilter.all),
                        deleteButtonTooltipMessage: tr('Remove filter'),
                        backgroundColor: AppColors.goldSoft,
                        side: const BorderSide(color: AppColors.gold),
                        labelStyle: AppText.body(
                          13,
                          color: AppColors.goldText,
                          weight: FontWeight.w600,
                        ),
                      ),
                    if (_sort != LeadSort.recent)
                      InputChip(
                        avatar: const Icon(
                          Icons.sort_rounded,
                          size: 18,
                          color: AppColors.goldText,
                        ),
                        label: Text(leadSortLabel(_sort)),
                        onDeleted: () => _apply(sort: LeadSort.recent),
                        deleteButtonTooltipMessage: tr('Default order'),
                        backgroundColor: AppColors.surface,
                        side: const BorderSide(color: AppColors.line),
                        labelStyle: AppText.body(13, weight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _reload,
                child: AsyncBody<List<LeadSummary>>(
                  future: _leads,
                  onRetry: _reload,
                  builder: (context, leads) {
                    if (leads.isEmpty) {
                      return ListView(
                        children: [
                          EmptyState(
                            icon: Icons.person_search_outlined,
                            title: tr('No lead here'),
                            message: tr(
                              'Change the stage, the filter or the search.',
                            ),
                          ),
                        ],
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: leads.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => LeadCard(
                        lead: leads[index],
                        onTap: () => _open(leads[index]),
                        onCall: () => callAndOfferLog(
                          leadId: leads[index].id,
                          name: leads[index].name,
                          phone: leads[index].phone,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LeadCard extends StatelessWidget {
  const LeadCard({
    super.key,
    required this.lead,
    required this.onTap,
    required this.onCall,
  });

  final LeadSummary lead;
  final VoidCallback onTap;

  /// Calls the lead ([CallLogPrompt.callAndOfferLog]: the call is logged).
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final (badgeBg, badgeFg) = stageColors(lead.stage?.name);
    final days = lead.daysSinceAction;
    final late = days != null && days > 2;
    final initials = lead.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: AppColors.goldSoft,
                    child: Text(
                      initials,
                      style: AppText.display(
                        15,
                        color: AppColors.goldText,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lead.name,
                          style: AppText.body(15, weight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          [lead.project, lead.unitType]
                              .whereType<String>()
                              .join(' · ')
                              .ifEmpty(tr('No project yet')),
                          style: AppText.body(13, color: AppColors.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (lead.stage != null)
                    StatusBadge(
                      lead.stage!.name,
                      background: badgeBg,
                      foreground: badgeFg,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  // tags and the last-contact label shrink first on narrow screens
                  Expanded(
                    child: Row(
                      children: [
                        if (lead.source != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 96),
                            child: _Tag(lead.source!),
                          ),
                        if (lead.isDuplicated) ...[
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 90),
                            child: StatusBadge.late(tr('Duplicate')),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            sinceLabel(lead.lastActionDate),
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body(
                              12,
                              color: late ? AppColors.red : AppColors.muted,
                              weight: late ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _SquareButton(
                    tooltip: tr('Call {name}', {'name': lead.name}),
                    icon: Icons.call_rounded,
                    dark: true,
                    onPressed: onCall,
                  ),
                  const SizedBox(width: 8),
                  _SquareButton(
                    tooltip: tr('WhatsApp {name}', {'name': lead.name}),
                    icon: Icons.chat_outlined,
                    onPressed: () => openWhatsApp(context, lead.phone),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: AppColors.cream,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.body(12, color: AppColors.muted),
    ),
  );
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.dark = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: dark ? AppColors.espresso : AppColors.surface,
        foregroundColor: dark ? AppColors.gold : AppColors.green,
        side: dark ? null : const BorderSide(color: AppColors.line),
      ),
    );
  }
}
