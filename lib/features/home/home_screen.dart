import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/notification_center.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../inbox/inbox_screen.dart';
import '../leads/lead_detail_screen.dart';
import '../leads/new_lead_screen.dart';
import '../profile/profile_screen.dart';
import '../reports/reports_screen.dart';
import '../requests/requests_screen.dart';
import '../search/search_screen.dart';
import '../units/project_calculator_screen.dart';
import '../shell.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<HomeSummary> _future;

  @override
  void initState() {
    super.initState();
    _future = _summary();
  }

  Future<void> _reload() async {
    final future = _summary();
    setState(() {
      _future = future;
    });
    context.read<NotificationCenter>().check();
    await future.catchError((_) => const HomeSummary());
  }

  /// The lead figures and today's agenda, for users with access to leads.
  Future<HomeSummary> _summary() =>
      (context.read<ShellTabs>().access?.leads ?? true)
      ? backendOf(context).home()
      : Future.value(const HomeSummary());

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return tr('Good morning');
    if (hour < 18) return tr('Good afternoon');
    return tr('Good evening');
  }

  Future<void> _profile() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    final tabs = context.read<ShellTabs>();
    // shortcuts follow the user's Odoo rights, like the tabs
    final access = tabs.access ?? AppAccess.all;
    return RefreshIndicator(
      color: AppColors.gold,
      onRefresh: _reload,
      child: FutureBuilder<HomeSummary>(
        future: _future,
        builder: (context, snapshot) {
          final summary = snapshot.data;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      color: AppColors.espresso,
                      padding: EdgeInsets.fromLTRB(
                        20,
                        MediaQuery.paddingOf(context).top + 18,
                        20,
                        76,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Semantics(
                                button: true,
                                label: tr('Account'),
                                child: InkWell(
                                  onTap: _profile,
                                  customBorder: const CircleBorder(),
                                  child: CircleAvatar(
                                    radius: 22,
                                    backgroundColor: AppColors.gold,
                                    child: Text(
                                      backend.user.initials,
                                      style: AppText.display(
                                        16,
                                        color: AppColors.espresso,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      appDateFormat('EEEE, d MMMM')
                                          .format(DateTime.now()),
                                      style: AppText.body(
                                        13,
                                        color: AppColors.mutedOnDark,
                                      ),
                                    ),
                                    // the whole name: smaller rather than cut
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: Text(
                                        tr('{greeting}, {name}', {
                                          'greeting': _greeting,
                                          'name': backend.user.firstName,
                                        }),
                                        style: AppText.display(
                                          20,
                                          color: AppColors.cream,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              RoundIconButton(
                                icon: Icons.search_rounded,
                                tooltip: tr('Search'),
                                dark: true,
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const SearchScreen(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              // the inbox: assignments, approvals, mentions
                              Builder(
                                builder: (context) {
                                  final unread = context
                                      .select<NotificationCenter, int>(
                                        (n) => n.unread,
                                      );
                                  return Badge(
                                    isLabelVisible: unread > 0,
                                    label: Text(
                                      unread > 99 ? '99+' : '$unread',
                                    ),
                                    backgroundColor: AppColors.red,
                                    child: RoundIconButton(
                                      icon: unread > 0
                                          ? Icons.notifications_rounded
                                          : Icons.notifications_none_rounded,
                                      tooltip: tr('Inbox'),
                                      dark: true,
                                      onPressed: () =>
                                          Navigator.of(context)
                                              .push(InboxScreen.route()),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                          if (backend.isDemo) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.espresso2,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Demo data · not connected to Odoo',
                                style: AppText.body(12, color: AppColors.gold),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: -50,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x14291A16),
                              blurRadius: 20,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            _Kpi(
                              label: tr('Done this month'),
                              value: summary?.doneThisMonth,
                            ),
                            _Kpi(
                              label: tr('Open leads'),
                              value: summary?.openLeads,
                              onTap: () => tabs.go(ShellTabs.leads),
                            ),
                            _Kpi(
                              label: tr('Overdue'),
                              value: summary?.overdue,
                              alert: (summary?.overdue ?? 0) > 0,
                              onTap: () => tabs.go(ShellTabs.tasks),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 70)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      if (access.createLead)
                        _QuickAction(
                          icon: Icons.person_add_alt_1_outlined,
                          label: tr('New lead'),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const NewLeadScreen(),
                            ),
                          ),
                        ),
                      if (access.leads)
                        _QuickAction(
                          icon: Icons.people_outline_rounded,
                          label: tr('My leads'),
                          onTap: () => tabs.go(ShellTabs.leads),
                        ),
                      if (access.units)
                        _QuickAction(
                          icon: Icons.apartment_outlined,
                          label: tr('Find unit'),
                          onTap: () => tabs.go(ShellTabs.units),
                        ),
                      _QuickAction(
                        icon: Icons.calculate_outlined,
                        label: tr('Calculator'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ProjectCalculatorScreen(),
                          ),
                        ),
                      ),
                      if (access.leads)
                        _QuickAction(
                          icon: Icons.insights_rounded,
                          label: tr('Reports'),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ReportsScreen(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _ApprovalsCard(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const RequestsScreen()),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
                  child: Text(
                    summary == null
                        ? tr('Today')
                        : (summary.today.length == 1
                              ? tr('Today · 1 action')
                              : tr('Today · {count} actions', {
                                  'count': summary.today.length,
                                })),
                    style: AppText.display(18),
                  ),
                ),
              ),
              if (snapshot.hasError)
                SliverToBoxAdapter(
                  child: ErrorState(
                    message: errorText(snapshot.error!),
                    onRetry: _reload,
                  ),
                )
              else if (summary == null)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.gold),
                    ),
                  ),
                )
              else if (summary.today.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.event_available_outlined,
                    title: tr('Nothing due today'),
                    message: tr('New activities appear here.'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverList.separated(
                    itemCount: summary.today.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _AgendaCard(
                      item: summary.today[index],
                      onTap: () {
                        final item = summary.today[index];
                        if (item.leadId != null) {
                          Navigator.of(context)
                              .push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      LeadDetailScreen(leadId: item.leadId!),
                                ),
                              )
                              .then((_) => _reload());
                        } else {
                          openInOdoo(context, backend, item.model, item.resId);
                        }
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    this.alert = false,
    this.onTap,
  });

  final String label;
  final int? value;
  final bool alert;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.body(12, color: AppColors.muted)),
              const SizedBox(height: 4),
              Text(
                value == null ? '–' : '$value',
                style: AppText.display(
                  24,
                  weight: FontWeight.w600,
                  color: alert ? AppColors.red : AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.line),
                ),
                child: Icon(icon, color: AppColors.espresso),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: AppText.body(12, weight: FontWeight.w500),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AgendaCard extends StatelessWidget {
  const _AgendaCard({required this.item, required this.onTap});

  final AgendaItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasTime = item.when.hour != 0 || item.when.minute != 0;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                child: Column(
                  children: [
                    Text(
                      hasTime
                          ? formatTime(item.when)
                          : formatShortDay(item.when),
                      style: AppText.display(15, weight: FontWeight.w600),
                    ),
                    if (item.late) ...[
                      const SizedBox(height: 3),
                      StatusBadge.late(tr('Late')),
                    ],
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 40,
                color: AppColors.line,
                margin: const EdgeInsets.symmetric(horizontal: 12),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: AppText.body(15, weight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.subtitle != null)
                      Text(
                        item.subtitle!,
                        style: AppText.body(13, color: AppColors.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Requests waiting for the user's approval (the Requests tab badge).
class _ApprovalsCard extends StatelessWidget {
  const _ApprovalsCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = context.watch<ShellTabs>().requestCount;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Material(
        color: AppColors.goldSoft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.gold),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(
                  Icons.how_to_reg_outlined,
                  color: AppColors.goldText,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 1
                            ? tr('1 request waits for your approval')
                            : tr('{count} requests wait for your approval', {
                                'count': count,
                              }),
                        style: AppText.body(
                          15,
                          color: AppColors.goldText,
                          weight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        tr('Approve, reject or send back from the app.'),
                        style: AppText.body(12, color: AppColors.goldText),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.goldText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
