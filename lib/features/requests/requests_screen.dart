import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/crm_backend.dart';
import '../../data/models.dart';
import '../../data/request_types.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../shell.dart';
import '../forms/record_form_screen.dart';
import 'request_detail_screen.dart';

/// Translated label and icon of a request model.
(String, String) requestTypeLabel(String model) {
  final type = requestTypeOf(model);
  return (tr(type?.label ?? model), type?.icon ?? 'payments');
}

IconData requestIcon(String icon) => switch (icon) {
  'shopping' => Icons.shopping_cart_outlined,
  'engineering' => Icons.engineering_outlined,
  'bolt' => Icons.bolt_outlined,
  'wallet' => Icons.account_balance_wallet_outlined,
  'reservation' => Icons.home_work_outlined,
  'quotation' => Icons.request_quote_outlined,
  'visit' => Icons.badge_outlined,
  'ticket' => Icons.support_agent_rounded,
  'ticket_internal' => Icons.confirmation_number_outlined,
  'memo' => Icons.sticky_note_2_outlined,
  'supplies' => Icons.inventory_2_outlined,
  'beneficiary' => Icons.account_box_outlined,
  'receipts' => Icons.receipt_long_outlined,
  'outgoing' => Icons.outbox_outlined,
  'contract' => Icons.handshake_outlined,
  'npv' => Icons.calculate_outlined,
  'broker' => Icons.storefront_outlined,
  'budget' => Icons.pie_chart_outline_rounded,
  'belongings' => Icons.backpack_outlined,
  'leave' => Icons.beach_access_outlined,
  'review' => Icons.star_outline_rounded,
  'maintenance' => Icons.build_outlined,
  'campaign' => Icons.campaign_outlined,
  'asset' => Icons.perm_media_outlined,
  _ => Icons.payments_outlined,
};

/// Status badge colors from the request state.
(Color, Color) requestStatusColors(String key) => switch (key) {
  'draft' => (AppColors.greySoft, AppColors.grey),
  'reject' ||
  'rejected' ||
  'cancel' ||
  'cancelled' => (AppColors.redSoft, AppColors.red),
  'approved' ||
  'payed' ||
  'final_approved' => (AppColors.greenSoft, AppColors.green),
  _ => (AppColors.amberSoft, AppColors.amber),
};

/// Payment, purchase, project, direct payment and petty cash requests:
/// the ones waiting for the user's approval, and his own.
/// The Approvals inbox: what waits for the user in every app, and his own
/// records; opened from the Apps tab and from Home.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  RequestBox _box = RequestBox.waiting;
  String? _model;

  /// Area filter (finance, sales, front desk, tickets...); null: all.
  RequestFamily? _family;
  late final Future<List<RequestType>> _types = backendOf(context)
      .availableRequestTypes();

  /// The types the user may create in Odoo (the + button).
  late final Future<List<RequestType>> _creatable = () async {
    final backend = backendOf(context);
    final types = await _types;
    final allowed = await Future.wait([
      for (final type in types)
        type.canCreate
            ? backend.canCreate(type.model).catchError((_) => false)
            : Future.value(false),
    ]);
    return [
      for (final (index, type) in types.indexed)
        if (allowed[index]) type,
    ];
  }();
  late Future<List<RequestSummary>> _requests;

  @override
  void initState() {
    super.initState();
    _requests = _fetch();
  }

  Future<List<RequestSummary>> _fetch() async {
    final list = await backendOf(context).requests(box: _box, model: _model);
    if (_box == RequestBox.waiting && _model == null && mounted) {
      context.read<ShellTabs>().setWaiting(list);
    }
    return list;
  }

  Future<void> _reload() async {
    setState(() {
      _requests = _fetch();
    });
    await _requests.catchError((_) => <RequestSummary>[]);
  }

  void _set({RequestBox? box, String? model, bool clearModel = false}) {
    _box = box ?? _box;
    _model = clearModel ? null : (model ?? _model);
    _reload();
  }

  void _setFamily(RequestFamily? family) {
    setState(() {
      _family = family;
      _model = null;
    });
    _reload();
  }

  bool _inFamily(String model) =>
      _family == null || requestTypeOf(model)?.family == _family;

  Future<void> _open(
    RequestSummary request, {
    List<RequestSummary> queue = const [],
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RequestQueueScreen.of(request, queue)),
    );
    if (changed == true && mounted) _reload();
  }

  Future<void> _newRequest(List<RequestType> types) async {
    final type = await showModalBottomSheet<RequestType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title: tr('New request')),
              const SizedBox(height: 10),
              for (final type in types)
                ListTile(
                  leading: Icon(
                    requestIcon(type.icon),
                    color: AppColors.goldDark,
                  ),
                  title: Text(tr(type.label)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(context, type),
                ),
            ],
          ),
        ),
      ),
    );
    if (type == null || !mounted) return;
    // the record's Odoo form, in the app
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            RecordFormScreen(model: type.model, title: tr(type.label)),
      ),
    );
    if (id == null || !mounted) return;
    _set(box: RequestBox.mine);
    await _open(
      RequestSummary(
        model: type.model,
        id: id,
        number: '',
        status: '',
        statusKey: '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FutureBuilder<List<RequestType>>(
        future: _creatable,
        builder: (context, snapshot) => (snapshot.data ?? const []).isEmpty
            ? const SizedBox.shrink()
            : FloatingActionButton.extended(
                heroTag: 'new-request',
                tooltip: tr('New request'),
                backgroundColor: AppColors.gold,
                foregroundColor: AppColors.espresso,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                onPressed: () => _newRequest(snapshot.data!),
                icon: const Icon(Icons.add_rounded),
                label: Text(tr('New request')),
              ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Text(tr('Approvals'), style: AppText.display(26)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Pill(
                      label: tr('Waiting for me'),
                      selected: _box == RequestBox.waiting,
                      onTap: () => _set(box: RequestBox.waiting),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Pill(
                      label: tr('My requests'),
                      selected: _box == RequestBox.mine,
                      onTap: () => _set(box: RequestBox.mine),
                    ),
                  ),
                ],
              ),
            ),
            FutureBuilder<List<RequestType>>(
              future: _types,
              builder: (context, snapshot) {
                final families = {
                  for (final type in snapshot.data ?? const <RequestType>[])
                    type.family,
                }.toList()..sort((a, b) => a.index.compareTo(b.index));
                if (families.length < 2) return const SizedBox.shrink();
                return SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    children: [
                      Pill(
                        label: tr('All'),
                        selected: _family == null,
                        onTap: () => _setFamily(null),
                      ),
                      for (final family in families) ...[
                        const SizedBox(width: 8),
                        Pill(
                          label: tr(family.label),
                          selected: _family == family,
                          onTap: () => _setFamily(family),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            SizedBox(
              height: 52,
              child: FutureBuilder<List<RequestType>>(
                future: _types,
                builder: (context, snapshot) => ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  children: [
                    Pill(
                      label: tr('All types'),
                      soft: true,
                      selected: _model == null,
                      onTap: () => _set(clearModel: true),
                    ),
                    for (final type in [
                      for (final t in snapshot.data ?? const <RequestType>[])
                        if (_family == null || t.family == _family) t,
                    ]) ...[
                      const SizedBox(width: 8),
                      Pill(
                        label: tr(type.label),
                        soft: true,
                        selected: _model == type.model,
                        onTap: () => _set(model: type.model),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _reload,
                child: AsyncBody<List<RequestSummary>>(
                  future: _requests,
                  onRetry: _reload,
                  loading: const SkeletonList(),
                  builder: (context, all) {
                    final requests = [
                      for (final r in all)
                        if (_inFamily(r.model)) r,
                    ];
                    if (requests.isEmpty) {
                      return ListView(
                        children: [
                          EmptyState(
                            icon: Icons.inbox_outlined,
                            title: _box == RequestBox.waiting
                                ? tr('No request waits for you')
                                : tr('No request yet'),
                            message: _box == RequestBox.waiting
                                ? tr(
                                    'Requests appear here when they reach your approval step.',
                                  )
                                : null,
                          ),
                        ],
                      );
                    }
                    final waiting = _box == RequestBox.waiting;
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: requests.length + (waiting ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (waiting && index == 0) {
                          return _InboxSummary(requests: requests);
                        }
                        final request = requests[index - (waiting ? 1 : 0)];
                        return RequestCard(
                          request: request,
                          showWait: waiting,
                          onTap: () => _open(request, queue: requests),
                        );
                      },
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

class RequestCard extends StatelessWidget {
  const RequestCard({
    super.key,
    required this.request,
    required this.onTap,
    this.showWait = false,
  });

  final RequestSummary request;
  final VoidCallback onTap;
  final bool showWait;

  @override
  Widget build(BuildContext context) {
    final type = requestTypeLabel(request.model);
    final (bg, fg) = requestStatusColors(request.statusKey);
    final late = request.waitingDays > followUpAfterDays;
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
                    radius: 20,
                    backgroundColor: AppColors.goldSoft,
                    child: Icon(
                      requestIcon(type.$2),
                      color: AppColors.goldText,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          request.number,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(15, weight: FontWeight.w600),
                        ),
                        Text(
                          type.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: StatusBadge(
                      niceLabel(request.status),
                      background: bg,
                      foreground: fg,
                    ),
                  ),
                ],
              ),
              if (request.description != null) ...[
                const SizedBox(height: 10),
                UserText(
                  request.description!,
                  besideTheApps: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(14, weight: FontWeight.w500, height: 1.3),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        request.customer,
                        request.requester,
                        if (request.date != null) formatShortDay(request.date),
                      ].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body(12, color: AppColors.muted),
                    ),
                  ),
                  if (request.amount != null)
                    Text(
                      formatAmount(request.amount!, request.currency),
                      style: AppText.display(17, weight: FontWeight.w600),
                    ),
                ],
              ),
              if (showWait &&
                  (request.turnSteps.isNotEmpty || request.assignedToMe)) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.how_to_reg_outlined,
                      size: 16,
                      color: AppColors.goldDark,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        request.turnSteps.isEmpty
                            ? tr('Assigned to you')
                            : niceLabel(request.turnSteps.first.label),
                        style: AppText.body(
                          13,
                          color: AppColors.goldDark,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    late
                        ? StatusBadge.late(waitLabel(request.waitingDays))
                        : StatusBadge.ok(waitLabel(request.waitingDays)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// What waits for the user, at a glance: how many, how many are late, and
/// the amounts to approve.
class _InboxSummary extends StatelessWidget {
  const _InboxSummary({required this.requests});

  final List<RequestSummary> requests;

  @override
  Widget build(BuildContext context) {
    final late = requests
        .where((r) => r.waitingDays > followUpAfterDays)
        .length;
    final totals = <String, double>{};
    for (final r in requests) {
      if (r.amount == null || r.amount == 0) continue;
      final currency = r.currency ?? '';
      totals[currency] = (totals[currency] ?? 0) + r.amount!;
    }
    // the main currency only: amounts of several currencies do not add up
    final main = totals.entries.isEmpty
        ? null
        : (totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
              .first;
    Widget stat(String value, String label, {Color? color}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: AppText.display(
                20,
                color: color ?? AppColors.ink,
                weight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body(12, color: AppColors.muted),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          stat('${requests.length}', tr('Waiting')),
          stat(
            '$late',
            tr('Late'),
            color: late > 0 ? AppColors.red : AppColors.ink,
          ),
          if (main != null)
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  stat(
                    formatAmount(
                      main.value,
                      main.key.isEmpty ? null : main.key,
                    ),
                    tr('To approve'),
                    color: AppColors.goldDark,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
