import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../state/favorite_menus.dart';
import '../../state/recent_records.dart';
import '../requests/request_detail_screen.dart';
import '../requests/requests_screen.dart';
import '../shell.dart';
import '../units/project_calculator_screen.dart';
import 'app_screen.dart';
import 'model_screen.dart';

/// Icon and colors of an ERP app (a family of models).
(IconData, Color, Color) appStyle(RequestFamily family) => switch (family) {
  RequestFamily.finance => (
    Icons.account_balance_outlined,
    AppColors.blueSoft,
    AppColors.blue,
  ),
  RequestFamily.sales => (
    Icons.real_estate_agent_outlined,
    AppColors.goldSoft,
    AppColors.goldText,
  ),
  RequestFamily.frontDesk => (
    Icons.badge_outlined,
    AppColors.greenSoft,
    AppColors.green,
  ),
  RequestFamily.support => (
    Icons.support_agent_rounded,
    AppColors.amberSoft,
    AppColors.amber,
  ),
  RequestFamily.hr => (Icons.groups_outlined, AppColors.redSoft, AppColors.red),
  RequestFamily.brokers => (
    Icons.storefront_outlined,
    AppColors.goldSoft,
    AppColors.goldText,
  ),
  RequestFamily.collections => (
    Icons.payments_outlined,
    AppColors.greenSoft,
    AppColors.green,
  ),
  RequestFamily.marketing => (
    Icons.campaign_outlined,
    AppColors.blueSoft,
    AppColors.blue,
  ),
};

/// The ERP apps of the user, like the Odoo home menu: only the apps whose
/// models his rights and menus open; each opens its own menu of models.
/// Leads and units keep their own tabs.
class AppsScreen extends StatefulWidget {
  const AppsScreen({super.key});

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
  late Future<List<RequestType>> _types = backendOf(context)
      .availableRequestTypes();
  late Future<List<RecentRecord>> _recent = _loadRecent();
  final _search = TextEditingController();
  String _query = '';

  String get _scope {
    final user = backendOf(context).user;
    return recentScope(user.id, user.login);
  }

  Future<List<RecentRecord>> _loadRecent() => RecentRecords.load(_scope);

  Future<void> _reload() async {
    final backend = backendOf(context);
    final tabs = context.read<ShellTabs>();
    setState(() {
      _types = backend.availableRequestTypes();
      _recent = _loadRecent();
    });
    await tabs.loadRequestCount(backend);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Opens a page; back on the tab, the recent records and counts refresh.
  Future<void> _open(Widget page) async {
    final backend = backendOf(context);
    final tabs = context.read<ShellTabs>();
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    setState(() {
      _recent = _loadRecent();
    });
    if (changed == true) await tabs.loadRequestCount(backend);
  }

  /// The menus (models) whose name or app matches the search.
  List<RequestType> _matches(List<RequestType> types) {
    final words = _query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    return [
      for (final type in types)
        if (words.every(
          (w) =>
              tr(type.label).toLowerCase().contains(w) ||
              type.label.toLowerCase().contains(w) ||
              tr(type.family.label).toLowerCase().contains(w),
        ))
          type,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tabs = context.watch<ShellTabs>();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.gold,
          onRefresh: _reload,
          child: AsyncBody<List<RequestType>>(
            future: _types,
            onRetry: _reload,
            builder: (context, types) {
              final families = <RequestFamily, List<RequestType>>{};
              for (final type in types) {
                families.putIfAbsent(type.family, () => []).add(type);
              }
              final apps = families.keys.toList()
                ..sort((a, b) => a.index.compareTo(b.index));
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  Text(tr('Apps'), style: AppText.display(26)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (text) => setState(() => _query = text.trim()),
                    decoration: InputDecoration(
                      hintText: tr('Search apps and menus'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      fillColor: AppColors.surface,
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Clear'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_query.isNotEmpty) ...[
                    for (final type in _matches(types)) ...[
                      _MenuResult(
                        type: type,
                        waiting: tabs.waitingIn([type.model]),
                        onTap: () => _open(ModelScreen(type: type)),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_matches(types).isEmpty)
                      EmptyState(
                        icon: Icons.search_off_rounded,
                        title: tr('No menu matches'),
                        message: tr(
                          'Try the name of a document, like "payment".',
                        ),
                      ),
                  ] else ...[
                    _InboxCard(
                      count: tabs.requestCount,
                      loaded: tabs.waitingLoaded,
                      onTap: () => _open(const RequestsScreen()),
                    ),
                    ListenableBuilder(
                      listenable: FavoriteMenus.of(_scope),
                      builder: (context, _) {
                        final byModel = {for (final t in types) t.model: t};
                        final favorites = [
                          for (final m in FavoriteMenus.of(_scope).models)
                            ?byModel[m],
                        ];
                        if (favorites.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                tr('Favorites').toUpperCase(),
                                style: AppText.label(),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final type in favorites)
                                    _FavoriteChip(
                                      type: type,
                                      waiting: tabs.waitingIn([type.model]),
                                      onTap: () =>
                                          _open(ModelScreen(type: type)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    FutureBuilder<List<RecentRecord>>(
                      future: _recent,
                      builder: (context, snapshot) {
                        final models = {for (final t in types) t.model};
                        final recent = [
                          for (final r
                              in snapshot.data ?? const <RecentRecord>[])
                            if (models.contains(r.model)) r,
                        ];
                        if (recent.isEmpty) return const SizedBox(height: 18);
                        return Padding(
                          padding: const EdgeInsets.only(top: 18, bottom: 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr('Recently opened').toUpperCase(),
                                      style: AppText.label(),
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      foregroundColor: AppColors.muted,
                                    ),
                                    onPressed: () async {
                                      await RecentRecords.clear(_scope);
                                      if (!mounted) return;
                                      setState(() {
                                        _recent = _loadRecent();
                                      });
                                    },
                                    child: Text(tr('Clear')),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 116,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: recent.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 10),
                                  itemBuilder: (context, index) => _RecentCard(
                                    record: recent[index],
                                    onTap: () => _open(
                                      RequestDetailScreen(
                                        model: recent[index].model,
                                        id: recent[index].id,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    Text(tr('Your apps').toUpperCase(), style: AppText.label()),
                    const SizedBox(height: 10),
                    if (apps.isEmpty)
                      EmptyState(
                        icon: Icons.apps_outlined,
                        title: tr('No app for your account'),
                        message: tr(
                          'The apps follow your access rights and menus in Odoo.',
                        ),
                      ),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.92,
                      children: [
                        for (final family in apps)
                          _AppTile(
                            family: family,
                            models: families[family]!.length,
                            waiting: tabs.waitingIn(
                              families[family]!.map((t) => t.model),
                            ),
                            onTap: () => _open(
                              AppScreen(
                                family: family,
                                types: families[family]!,
                              ),
                            ),
                          ),
                        if (tabs.access?.units ?? true)
                          _Tile(
                            icon: Icons.calculate_outlined,
                            background: AppColors.goldSoft,
                            foreground: AppColors.goldText,
                            label: tr('Investment calculator'),
                            onTap: () => _open(const ProjectCalculatorScreen()),
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _InboxCard extends StatelessWidget {
  const _InboxCard({
    required this.count,
    required this.loaded,
    required this.onTap,
  });

  final int count;
  final bool loaded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.espresso,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.gold,
                child: Icon(Icons.inbox_rounded, color: AppColors.espresso),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Approvals'),
                      style: AppText.display(18, color: AppColors.cream),
                    ),
                    Text(
                      !loaded
                          ? tr('Checking what waits for you…')
                          : count == 0
                          ? tr('Nothing waits for you')
                          : count == 1
                          ? tr('1 item waits for you in your apps')
                          : tr('{count} items wait for you in your apps', {
                              'count': count,
                            }),
                      style: AppText.body(13, color: AppColors.mutedOnDark),
                    ),
                  ],
                ),
              ),
              if (count > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.red,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$count',
                    style: AppText.body(
                      13,
                      color: Colors.white,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.mutedOnDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({
    required this.family,
    required this.models,
    required this.waiting,
    required this.onTap,
  });

  final RequestFamily family;
  final int models;
  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, background, foreground) = appStyle(family);
    return _Tile(
      icon: icon,
      background: background,
      foreground: foreground,
      label: tr(family.label),
      badge: waiting,
      onTap: onTap,
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.background,
    required this.foreground,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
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
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: AppColors.red,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, color: foreground, size: 28),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: AppText.body(13, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A menu found by the search: its name, its app, what waits in it.
class _MenuResult extends StatelessWidget {
  const _MenuResult({
    required this.type,
    required this.waiting,
    required this.onTap,
  });

  final RequestType type;
  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (_, background, foreground) = appStyle(type.family);
    final icon = requestIcon(requestTypeLabel(type.model).$2);
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onTap: onTap,
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: foreground, size: 22),
        ),
        title: Text(
          tr(type.label),
          style: AppText.body(15, weight: FontWeight.w600),
        ),
        subtitle: Text(
          tr(type.family.label),
          style: AppText.body(12, color: AppColors.muted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FavoriteStar(model: type.model),
            if (waiting > 0)
              Badge(label: Text('$waiting'), backgroundColor: AppColors.red),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }
}

/// A record opened lately: number, kind, status.
class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.record, required this.onTap});

  final RecentRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final type = requestTypeLabel(record.model);
    return SizedBox(
      width: 196,
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      requestIcon(type.$2),
                      size: 16,
                      color: AppColors.goldDark,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        type.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(11.5, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  record.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(14.5, weight: FontWeight.w600),
                ),
                if (record.description != null)
                  UserText(
                    record.description!,
                    besideTheApps: true,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(12, color: AppColors.muted),
                  ),
                const Spacer(),
                if (record.status != null && record.status!.isNotEmpty)
                  StatusBadge(
                    niceLabel(record.status!),
                    background: AppColors.goldSoft,
                    foreground: AppColors.goldText,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A starred menu on the Apps tab.
class _FavoriteChip extends StatelessWidget {
  const _FavoriteChip({
    required this.type,
    required this.waiting,
    required this.onTap,
  });

  final RequestType type;
  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (_, background, foreground) = appStyle(type.family);
    return Material(
      color: AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: AppColors.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: background,
                child: Icon(
                  requestIcon(requestTypeLabel(type.model).$2),
                  size: 16,
                  color: foreground,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tr(type.label),
                style: AppText.body(13, weight: FontWeight.w600),
              ),
              if (waiting > 0) ...[
                const SizedBox(width: 8),
                Badge(label: Text('$waiting'), backgroundColor: AppColors.red),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
