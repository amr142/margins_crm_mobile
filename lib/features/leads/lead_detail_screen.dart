import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../requests/request_detail_screen.dart';
import '../units/units_screen.dart';
import 'add_action_screen.dart';
import '../calls/customer_calls_card.dart';
import 'call_log_prompt.dart';
import 'lead_actions_sheet.dart';
import '../../l10n/l10n.dart';

class LeadDetailScreen extends StatefulWidget {
  const LeadDetailScreen({super.key, required this.leadId});

  final int leadId;

  @override
  State<LeadDetailScreen> createState() => _LeadDetailScreenState();
}

enum _Tab { overview, timeline, deals }

class _LeadDetailScreenState extends State<LeadDetailScreen>
    with CallLogPrompt {
  @override
  void onCallLogged() => _reload();

  late Future<LeadDetail> _lead;
  late Future<List<TimelineEntry>> _timeline;
  late Future<LeadDeals> _deals;

  /// The lead buttons the website shows this user; null while loading.
  LeadAccess? _access;
  _Tab _tab = _Tab.overview;
  TimelineKind? _kind;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    _load();
    readNotifications(context, 'crm.lead', widget.leadId, _lead);
  }

  void _load() {
    _loads++;
    final backend = backendOf(context);
    _lead = backend.lead(widget.leadId);
    _timeline = backend.timeline(widget.leadId);
    _deals = backend.deals(widget.leadId);
    backend.leadAccess(widget.leadId).catchError((_) => LeadAccess.none).then((
      access,
    ) {
      if (mounted) {
        setState(() {
          _access = access;
        });
      }
    });
  }

  Future<void> _reload() async {
    setState(_load);
    await _lead.catchError((_) => const LeadDetail(id: 0, name: ''));
  }

  Future<void> _addAction(LeadDetail lead) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AddActionScreen(lead: lead),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _actions(LeadDetail lead) async {
    final result = await showModalBottomSheet<LeadActionResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          LeadActionsSheet(lead: lead, access: _access ?? LeadAccess.none),
    );
    if (!mounted || result == null) return;
    if (result == LeadActionResult.showHistory) {
      setState(() => _tab = _Tab.timeline);
    } else if (result == LeadActionResult.showDeals) {
      setState(() => _tab = _Tab.deals);
    } else {
      _reload();
    }
  }

  /// A quotation or reservation, with the buttons the website shows the user.
  Future<void> _openDocument(String model, int id) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RequestDetailScreen(model: model, id: id),
      ),
    );
    if (changed == true && mounted) _reload();
  }

  Future<void> _duplicate(LeadDetail lead, bool accept) async {
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => accept
          ? backend.acceptDuplicate(lead.id)
          : backend.skipDuplicate(lead.id),
      success: accept ? tr('Duplicate accepted') : tr('Lead skipped'),
    );
    if (ok && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AsyncBody<LeadDetail>(
        future: _lead,
        onRetry: _reload,
        builder: (context, lead) => Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _reload,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _Header(
                      lead: lead,
                      onMore: () => _actions(lead),
                      onCall: () => callAndOfferLog(
                        leadId: lead.id,
                        name: lead.name,
                        phone: lead.phone,
                      ),
                    ),
                    if (lead.isDuplicated)
                      _DuplicateBanner(
                        lead: lead,
                        canAccept: _access?.acceptDuplicate ?? false,
                        canSkip: _access?.skipDuplicate ?? false,
                        onDecision: (accept) => _duplicate(lead, accept),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          Pill(
                            label: tr('Overview'),
                            selected: _tab == _Tab.overview,
                            onTap: () => setState(() => _tab = _Tab.overview),
                          ),
                          Pill(
                            label: tr('Timeline'),
                            selected: _tab == _Tab.timeline,
                            onTap: () => setState(() => _tab = _Tab.timeline),
                          ),
                          FutureBuilder<LeadDeals>(
                            future: _deals,
                            builder: (context, snapshot) => Pill(
                              label: tr('Deals'),
                              trailing: snapshot.hasData
                                  ? '${snapshot.data!.count}'
                                  : null,
                              selected: _tab == _Tab.deals,
                              onTap: () => setState(() => _tab = _Tab.deals),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: switch (_tab) {
                        _Tab.overview => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomerCallsCard(
                              key: ValueKey('calls-$_loads'),
                              model: 'crm.lead',
                              id: lead.id,
                              onCall: (number) => callAndOfferLog(
                                leadId: lead.id,
                                name: lead.name,
                                phone: number,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _Overview(lead: lead),
                          ],
                        ),
                        _Tab.timeline => _timelineView(),
                        _Tab.deals => _dealsView(lead),
                      },
                    ),
                  ],
                ),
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
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => UnitsScreen(
                            pickForQuotation: true,
                            clientName: lead.name,
                          ),
                        ),
                      ),
                      child: Text(tr('Quotation')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 14,
                    child: FilledButton(
                      // the Add Action button of Odoo needs its group
                      onPressed: _access?.addAction ?? false
                          ? () => _addAction(lead)
                          : null,
                      child: Text(tr('Add action')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timelineView() {
    return AsyncBody<List<TimelineEntry>>(
      future: _timeline,
      onRetry: _reload,
      builder: (context, entries) {
        final shown = entries
            .where((e) => _kind == null || e.kind == _kind)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill(
                  label: tr('All'),
                  selected: _kind == null,
                  onTap: () => setState(() => _kind = null),
                ),
                Pill(
                  label: tr('Actions'),
                  selected: _kind == TimelineKind.action,
                  onTap: () => setState(() => _kind = TimelineKind.action),
                ),
                Pill(
                  label: tr('Stages'),
                  selected: _kind == TimelineKind.stage,
                  onTap: () => setState(() => _kind = TimelineKind.stage),
                ),
                Pill(
                  label: tr('Re-assign'),
                  selected: _kind == TimelineKind.reassign,
                  onTap: () => setState(() => _kind = TimelineKind.reassign),
                ),
                Pill(
                  label: tr('Follow-ups'),
                  selected: _kind == TimelineKind.followUp,
                  onTap: () => setState(() => _kind = TimelineKind.followUp),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (shown.isEmpty)
              EmptyState(
                icon: Icons.history_rounded,
                title: tr('No history yet'),
              )
            else
              for (final (index, entry) in shown.indexed)
                _TimelineTile(entry: entry, last: index == shown.length - 1),
          ],
        );
      },
    );
  }

  Widget _dealsView(LeadDetail lead) {
    final backend = backendOf(context);
    return AsyncBody<LeadDeals>(
      future: _deals,
      onRetry: _reload,
      builder: (context, deals) => Column(
        children: [
          SectionCard(
            title: tr('Quotations · {count}', {
              'count': deals.quotations.length,
            }),
            children: deals.quotations.isEmpty
                ? [
                    Text(
                      tr('No quotation yet.'),
                      style: AppText.body(13, color: AppColors.muted),
                    ),
                  ]
                : [
                    for (final (index, q) in deals.quotations.indexed)
                      _DealRow(
                        title: q.name,
                        subtitle: [
                          q.unit,
                          if (q.amount != null) formatMillions(q.amount),
                        ].whereType<String>().join(' · '),
                        status: q.state,
                        last: index == deals.quotations.length - 1,
                        onTap: () => _openDocument('sales.quotation', q.id),
                      ),
                  ],
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: tr('Reservations · {count}', {
              'count': deals.reservations.length,
            }),
            children: deals.reservations.isEmpty
                ? [
                    Text(
                      'No reservation yet. Move the lead to the pre-reserved stage with Add action to reserve.',
                      style: AppText.body(13, color: AppColors.muted),
                    ),
                  ]
                : [
                    for (final (index, r) in deals.reservations.indexed)
                      _DealRow(
                        title: r.name,
                        subtitle: [
                          r.unit,
                          if (r.date != null) formatDay(r.date),
                        ].whereType<String>().join(' · '),
                        status: r.state,
                        last: index == deals.reservations.length - 1,
                        onTap: () => _openDocument('unit.reservation', r.id),
                      ),
                  ],
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: tr('Payments'),
            children: [
              for (final p in deals.payments)
                _DealRow(
                  title: p.name,
                  subtitle: formatDay(p.date),
                  status: '${formatMoney(p.amount)} · ${p.state}',
                  onTap: () =>
                      openInOdoo(context, backend, 'account.payment', p.id),
                ),
              InfoRow(tr('Total payments'), formatMoney(deals.totalPayments)),
              InfoRow(
                tr('Confirmed'),
                formatMoney(deals.confirmedPayments),
                last: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.lead,
    required this.onMore,
    required this.onCall,
  });

  final LeadDetail lead;
  final VoidCallback onMore;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final progress = lead.stageTotal <= 1
        ? 1.0
        : (lead.stageIndex + 1) / lead.stageTotal;
    return Container(
      color: AppColors.espresso,
      padding: EdgeInsets.fromLTRB(
        16,
        MediaQuery.paddingOf(context).top + 8,
        16,
        20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RoundIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: tr('Back'),
                dark: true,
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text(
                  tr('LEAD · {ref}', {'ref': lead.reference ?? lead.id}),
                  textAlign: TextAlign.center,
                  style: AppText.label(color: AppColors.gold)
                      .copyWith(letterSpacing: 2),
                ),
              ),
              RoundIconButton(
                icon: Icons.more_horiz_rounded,
                tooltip: tr('All lead actions'),
                dark: true,
                onPressed: onMore,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(lead.name, style: AppText.display(28, color: AppColors.cream)),
          const SizedBox(height: 4),
          Text(
            [
              tr('Salesperson: {name}', {'name': lead.salesperson ?? '-'}),
              lead.team,
            ].whereType<String>().join(' · '),
            style: AppText.body(14, color: AppColors.mutedOnDark),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              color: AppColors.gold,
              backgroundColor: AppColors.espressoLine,
              semanticsLabel: tr('Stage progress'),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                tr('Stage: '),
                style: AppText.body(12, color: AppColors.mutedOnDark),
              ),
              Expanded(
                child: Text(
                  lead.stage?.name ?? '-',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(
                    12,
                    color: AppColors.cream,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  'Changes with Add action',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppText.body(12, color: AppColors.mutedOnDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _ContactButton(
                icon: Icons.call_rounded,
                label: tr('Call'),
                primary: true,
                onTap: onCall,
              ),
              const SizedBox(width: 8),
              _ContactButton(
                icon: Icons.chat_outlined,
                label: tr('WhatsApp'),
                onTap: () => openWhatsApp(context, lead.phone),
              ),
              const SizedBox(width: 8),
              _ContactButton(
                icon: Icons.mail_outline_rounded,
                label: tr('Email'),
                onTap: () => sendEmail(context, lead.email),
              ),
              const SizedBox(width: 8),
              _ContactButton(
                icon: Icons.place_outlined,
                label: tr('Location'),
                onTap: () => _openMap(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openMap(BuildContext context) {
    final address = lead.address;
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('No address on this lead yet.'))),
      );
      return;
    }
    openInMaps(context, address);
  }
}

class _ContactButton extends StatelessWidget {
  const _ContactButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? AppColors.espresso : AppColors.cream;
    return Expanded(
      child: Material(
        color: primary ? AppColors.gold : AppColors.espresso2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 19, color: fg),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: AppText.body(
                    12,
                    color: fg,
                    weight: primary ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DuplicateBanner extends StatelessWidget {
  const _DuplicateBanner({
    required this.lead,
    required this.onDecision,
    this.canAccept = false,
    this.canSkip = false,
  });

  final bool canAccept;
  final bool canSkip;

  final LeadDetail lead;
  final ValueChanged<bool> onDecision;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5A98E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.copy_all_rounded,
                color: AppColors.red,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Possible duplicate'),
                  style: AppText.body(
                    14,
                    color: AppColors.red,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (lead.duplicateOf != null) ...[
            const SizedBox(height: 4),
            Text(
              lead.duplicateOf!,
              style: AppText.body(13, color: AppColors.muted),
            ),
          ],
          if (lead.canManageDuplicate && (canAccept || canSkip)) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (canSkip)
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(42),
                        side: const BorderSide(color: AppColors.line),
                      ),
                      onPressed: () => onDecision(false),
                      child: Text(tr('Skip lead')),
                    ),
                  ),
                if (canSkip && canAccept) const SizedBox(width: 8),
                if (canAccept)
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(42),
                      ),
                      onPressed: () => onDecision(true),
                      child: Text(tr('Accept')),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr('To merge, use All lead actions → Merge.'),
              style: AppText.body(11, color: AppColors.muted),
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text(
              tr('A duplicate manager will accept, merge or skip it.'),
              style: AppText.body(12, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.lead});

  final LeadDetail lead;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SectionCard(
          title: tr('Interest'),
          children: [
            InfoRow(tr('Project'), lead.project),
            InfoRow(tr('Unit type'), lead.unitType),
            InfoRow(tr('Unit'), lead.unit),
            InfoRow(tr('Last feedback'), lead.lastFeedback, last: true),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: tr('Contact'),
          children: [
            InfoRow(tr('Email'), lead.email),
            InfoRow(tr('Address'), lead.address, last: true),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: tr('Source'),
          children: [
            InfoRow(tr('Source'), lead.source),
            if (lead.campaign != null) InfoRow(tr('Campaign'), lead.campaign),
            InfoRow(
              tr('Broker lead'),
              lead.isBroker ? 'Yes' : 'No',
              last: !lead.isBroker,
            ),
            if (lead.isBroker) ...[
              InfoRow(tr('Broker company'), lead.brokerCompany),
              InfoRow(
                tr('Broker sales'),
                [
                  lead.brokerSalesName,
                  lead.brokerSalesMobile,
                ].whereType<String>().join(' · '),
              ),
              InfoRow(tr('CIL date'), formatDay(lead.cilDate), last: true),
            ],
          ],
        ),
      ],
    );
  }
}

class _TimelineTile extends StatelessWidget {
  const _TimelineTile({required this.entry, required this.last});

  final TimelineEntry entry;
  final bool last;

  Color get _color => switch (entry.kind) {
    TimelineKind.action => AppColors.gold,
    TimelineKind.stage => AppColors.blue,
    TimelineKind.reassign => AppColors.red,
    TimelineKind.followUp => AppColors.green,
  };

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!last)
                  Expanded(child: Container(width: 2, color: AppColors.line)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          entry.title,
                          style: AppText.body(14, weight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatShortDay(entry.when),
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ],
                  ),
                  if (entry.note != null && entry.note!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        entry.note!,
                        style: AppText.body(13, color: AppColors.muted),
                      ),
                    ),
                  if (entry.user != null || !entry.done)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [
                          if (!entry.done) 'Scheduled',
                          entry.user,
                        ].whereType<String>().join(' · '),
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DealRow extends StatelessWidget {
  const _DealRow({
    required this.title,
    required this.status,
    this.subtitle,
    this.onTap,
    this.last = false,
  });

  final String title;
  final String? subtitle;
  final String status;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body(14, weight: FontWeight.w600)),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      style: AppText.body(12, color: AppColors.muted),
                    ),
                ],
              ),
            ),
            StatusBadge(
              status,
              background: AppColors.amberSoft,
              foreground: AppColors.amber,
            ),
          ],
        ),
      ),
    );
  }
}
