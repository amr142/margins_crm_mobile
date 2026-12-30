import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../forms/record_form_screen.dart';
import '../requests/request_detail_screen.dart';
import '../requests/requests_screen.dart';
import '../shell.dart';
import 'app_screen.dart';

/// How the list is sorted.
enum _Sort { newest, oldest, amount, waiting }

/// The records of one model, like its list view in Odoo: what waits for the
/// user, his own records, or all he can see (Odoo's record rules), with a
/// search; "+" opens a new record in Odoo when he may create one.
class ModelScreen extends StatefulWidget {
  const ModelScreen({super.key, required this.type});

  final RequestType type;

  @override
  State<ModelScreen> createState() => _ModelScreenState();
}

class _ModelScreenState extends State<ModelScreen> {
  RequestBox _box = RequestBox.waiting;
  String _search = '';

  /// Only the records of this status (null: all).
  String? _status;
  _Sort _sort = _Sort.newest;
  Timer? _debounce;
  bool _changed = false;
  late Future<List<RequestSummary>> _records = _fetch();
  late final Future<bool> _canCreate = widget.type.canCreate
      ? backendOf(context).canCreate(widget.type.model).catchError((_) => false)
      : Future.value(false);

  Future<List<RequestSummary>> _fetch() => backendOf(context).requests(
    box: _box,
    model: widget.type.model,
    search: _box == RequestBox.waiting ? '' : _search,
  );

  Future<void> _reload() async {
    setState(() {
      _records = _fetch();
    });
    await _records.catchError((_) => <RequestSummary>[]);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  List<RequestSummary> _sorted(List<RequestSummary> records) {
    final far = DateTime(1900);
    int byDate(RequestSummary a, RequestSummary b) =>
        (a.date ?? far).compareTo(b.date ?? far);
    return switch (_sort) {
      _Sort.newest => [...records]..sort((a, b) => byDate(b, a)),
      _Sort.oldest => [...records]..sort(byDate),
      _Sort.amount => [
        ...records,
      ]..sort((a, b) => (b.amount ?? 0).compareTo(a.amount ?? 0)),
      _Sort.waiting =>
        [...records]..sort(
          (a, b) => (a.waitingSince ?? a.date ?? far).compareTo(
            b.waitingSince ?? b.date ?? far,
          ),
        ),
    };
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _search = text;
      _reload();
    });
  }

  /// A new record with its Odoo form, then its page.
  Future<void> _create(RequestType type) async {
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            RecordFormScreen(model: type.model, title: tr(type.label)),
      ),
    );
    if (id == null || !mounted) return;
    _box = RequestBox.mine;
    _changed = true;
    await _open(
      RequestSummary(
        model: type.model,
        id: id,
        number: '',
        status: '',
        statusKey: '',
      ),
    );
    _reload();
  }

  Future<void> _open(
    RequestSummary request, {
    List<RequestSummary> queue = const [],
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RequestQueueScreen.of(request, queue)),
    );
    if (changed == true && mounted) {
      _changed = true;
      _reload();
      context.read<ShellTabs>().loadRequestCount(backendOf(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr(type.label)),
          leading: IconButton(
            tooltip: tr('Back'),
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
          actions: [
            FavoriteStar(model: type.model),
            PopupMenuButton<_Sort>(
              tooltip: tr('Sort'),
              icon: const Icon(Icons.sort_rounded),
              initialValue: _sort,
              onSelected: (sort) => setState(() => _sort = sort),
              itemBuilder: (_) => [
                for (final (sort, label) in [
                  (_Sort.newest, tr('Newest first')),
                  (_Sort.oldest, tr('Oldest first')),
                  (_Sort.amount, tr('Highest amount')),
                  (_Sort.waiting, tr('Waiting longest')),
                ])
                  CheckedPopupMenuItem(
                    value: sort,
                    checked: sort == _sort,
                    child: Text(label),
                  ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        floatingActionButton: FutureBuilder<bool>(
          future: _canCreate,
          builder: (context, snapshot) => snapshot.data != true
              ? const SizedBox.shrink()
              : FloatingActionButton.extended(
                  heroTag: 'new-${type.model}',
                  tooltip: tr('New'),
                  backgroundColor: AppColors.gold,
                  foregroundColor: AppColors.espresso,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  onPressed: () => _create(type),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(tr('New')),
                ),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  for (final (box, label) in [
                    (RequestBox.waiting, tr('To do')),
                    (RequestBox.mine, tr('Mine')),
                    (RequestBox.all, tr('All')),
                  ]) ...[
                    Expanded(
                      child: Pill(
                        label: label,
                        selected: _box == box,
                        onTap: () {
                          _box = box;
                          _status = null;
                          _reload();
                        },
                      ),
                    ),
                    if (box != RequestBox.all) const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            if (_box != RequestBox.waiting)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TextField(
                  onChanged: _onSearch,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr('Search by number, name or customer'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    fillColor: AppColors.surface,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _reload,
                child: AsyncBody<List<RequestSummary>>(
                  future: _records,
                  onRetry: _reload,
                  loading: const SkeletonList(),
                  builder: (context, all) {
                    // the statuses found, in the order of the list
                    final statuses = <String, int>{};
                    for (final r in all) {
                      if (r.status.isEmpty) continue;
                      statuses[r.status] = (statuses[r.status] ?? 0) + 1;
                    }
                    final status = statuses.containsKey(_status)
                        ? _status
                        : null;
                    final records = _sorted([
                      for (final r in all)
                        if (status == null || r.status == status) r,
                    ]);
                    if (all.isEmpty) {
                      return ListView(
                        children: [
                          EmptyState(
                            icon: Icons.inbox_outlined,
                            title: switch (_box) {
                              RequestBox.waiting => tr('Nothing waits for you'),
                              RequestBox.mine => tr('No record of yours'),
                              RequestBox.all => tr('No record'),
                            },
                            message: _box == RequestBox.waiting
                                ? tr(
                                    'Records appear here when a step is yours.',
                                  )
                                : null,
                          ),
                        ],
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: records.length + 1,
                      separatorBuilder: (_, index) =>
                          SizedBox(height: index == 0 ? 6 : 10),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          // how many, and how much when they carry amounts
                          final total = records.fold<double>(
                            0,
                            (sum, r) => sum + (r.amount ?? 0),
                          );
                          final currencies = {
                            for (final r in records)
                              if (r.amount != null) r.currency,
                          };
                          final counts = Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    records.length == 1
                                        ? tr('1 record')
                                        : tr('{count} records', {
                                            'count': records.length,
                                          }),
                                    style: AppText.body(
                                      13,
                                      color: AppColors.muted,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (total > 0 && currencies.length == 1)
                                  Text(
                                    tr('Total {amount}', {
                                      'amount': formatAmount(
                                        total,
                                        currencies.first,
                                      ),
                                    }),
                                    style: AppText.body(
                                      13,
                                      color: AppColors.goldDark,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          );
                          if (statuses.length < 2) return counts;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: 38,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    Pill(
                                      label: tr('All statuses'),
                                      soft: true,
                                      selected: status == null,
                                      onTap: () =>
                                          setState(() => _status = null),
                                    ),
                                    for (final entry in statuses.entries) ...[
                                      const SizedBox(width: 8),
                                      Pill(
                                        label:
                                            '${niceLabel(entry.key)} · ${entry.value}',
                                        soft: true,
                                        selected: status == entry.key,
                                        onTap: () =>
                                            setState(() => _status = entry.key),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              counts,
                            ],
                          );
                        }
                        final request = records[index - 1];
                        final card = RequestCard(
                          request: request,
                          showWait: _box == RequestBox.waiting,
                          onTap: () => _open(request, queue: records),
                        );
                        if (_sort != _Sort.newest && _sort != _Sort.oldest) {
                          return card;
                        }
                        final group = dateGroup(request.date);
                        if (index > 1 &&
                            dateGroup(records[index - 2].date) == group) {
                          return card;
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                              child: Text(
                                group.toUpperCase(),
                                style: AppText.label(),
                              ),
                            ),
                            card,
                          ],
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
