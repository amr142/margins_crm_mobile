import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/crm_backend.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../leads/call_log_prompt.dart';
import '../leads/lead_detail_screen.dart';
import '../leads/leads_screen.dart';
import '../requests/request_detail_screen.dart';
import '../requests/requests_screen.dart';
import '../units/unit_detail_screen.dart';

class SearchResults {
  const SearchResults({
    this.leads = const [],
    this.units = const [],
    this.requests = const [],
  });

  final List<LeadSummary> leads;
  final List<Unit> units;
  final List<RequestSummary> requests;

  bool get isEmpty => leads.isEmpty && units.isEmpty && requests.isEmpty;
}

/// One search over leads (name, phone, e-mail), units (code) and requests
/// (number, description). Odoo's record rules decide what each user finds.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with CallLogPrompt {
  final _text = TextEditingController();
  Timer? _debounce;
  Future<SearchResults>? _results;

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final query = value.trim();
      setState(() {
        _results = query.length < 2 ? null : _search(query);
      });
    });
  }

  Future<SearchResults> _search(String query) async {
    final backend = backendOf(context);
    // each part is independent: one failing does not hide the others
    Future<List<T>> safe<T>(Future<List<T>> future) =>
        future.catchError((_) => <T>[]);
    final results = await Future.wait([
      safe(backend.leads(search: query, scope: LeadScope.all, limit: 15)),
      safe(backend.findUnits(query)),
      safe(backend.findRequests(query)),
    ]);
    return SearchResults(
      leads: results[0] as List<LeadSummary>,
      units: results[1] as List<Unit>,
      requests: results[2] as List<RequestSummary>,
    );
  }

  void _refresh() {
    final query = _text.text.trim();
    if (query.length >= 2) {
      setState(() {
        _results = _search(query);
      });
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _text,
          autofocus: true,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Search leads, units, requests'),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
        ),
        actions: [
          IconButton(
            tooltip: tr('Clear'),
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              _text.clear();
              _onChanged('');
            },
          ),
        ],
      ),
      body: _results == null
          ? EmptyState(
              icon: Icons.search_rounded,
              title: tr('Search everything'),
              message: tr(
                'Type at least 2 letters: a client name or phone, a unit code, or a request number.',
              ),
            )
          : AsyncBody<SearchResults>(
              future: _results,
              onRetry: _refresh,
              builder: (context, results) {
                if (results.isEmpty) {
                  return EmptyState(
                    icon: Icons.search_off_rounded,
                    title: tr('No results'),
                    message: tr('Try another name, number or code.'),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    if (results.leads.isNotEmpty) ...[
                      _Section(tr('Leads'), results.leads.length),
                      for (final lead in results.leads) ...[
                        LeadCard(
                          lead: lead,
                          onTap: () => _open(LeadDetailScreen(leadId: lead.id)),
                          onCall: () => callAndOfferLog(
                            leadId: lead.id,
                            name: lead.name,
                            phone: lead.phone,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                    if (results.units.isNotEmpty) ...[
                      _Section(tr('Units'), results.units.length),
                      for (final unit in results.units) ...[
                        _UnitTile(
                          unit: unit,
                          onTap: () => _open(UnitDetailScreen(unitId: unit.id)),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                    if (results.requests.isNotEmpty) ...[
                      _Section(tr('Requests'), results.requests.length),
                      for (final request in results.requests) ...[
                        RequestCard(
                          request: request,
                          onTap: () => _open(
                            RequestDetailScreen(
                              model: request.model,
                              id: request.id,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ],
                );
              },
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.count);

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
    child: Text('${title.toUpperCase()} · $count', style: AppText.label()),
  );
}

class _UnitTile extends StatelessWidget {
  const _UnitTile({required this.unit, required this.onTap});

  final Unit unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = unitStatusStyle(unit.status);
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
          child: Row(
            children: [
              const CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.goldSoft,
                child: Icon(
                  Icons.apartment_outlined,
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
                      unit.code,
                      style: AppText.body(15, weight: FontWeight.w600),
                    ),
                    Text(
                      [
                        unit.building,
                        if (unit.price != null) formatAmount(unit.price!, null),
                      ].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body(12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: StatusBadge(label, background: bg, foreground: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
