import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../../data/request_types.dart';
import '../leads/lead_detail_screen.dart';
import '../requests/request_detail_screen.dart';
import '../shell.dart';
import '../../l10n/l10n.dart';

/// Records waiting for the user. With the My Tasks module installed on Odoo
/// it shows the same tiles as the My Tasks dashboard; else the user's activities.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  late Future<List<TaskGroup>> _groups;
  bool _lateOnly = false;

  @override
  void initState() {
    super.initState();
    _groups = backendOf(context).tasks();
  }

  Future<void> _reload() async {
    setState(() {
      _groups = backendOf(context).tasks();
    });
    await _groups.catchError((_) => <TaskGroup>[]);
  }

  void _open(TaskItem item) {
    if (item.model == 'crm.lead' && item.resId != null) {
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => LeadDetailScreen(leadId: item.resId!),
            ),
          )
          .then((_) => _reload());
    } else if (item.model != null &&
        item.resId != null &&
        requestTypeOf(item.model!) != null) {
      // requests open in the app, with their approval wizard
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) =>
                  RequestDetailScreen(model: item.model!, id: item.resId!),
            ),
          )
          .then((_) => _reload());
    } else {
      openInOdoo(context, backendOf(context), item.model, item.resId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.gold,
        onRefresh: _reload,
        child: AsyncBody<List<TaskGroup>>(
          future: _groups,
          onRetry: _reload,
          builder: (context, groups) {
            final items = [for (final g in groups) ...g.items];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) {
                context.read<ShellTabs>().setTaskCount(items.length);
              }
            });
            final late = items.where((i) => i.late).length;
            final shown = [
              for (final g in groups)
                if (!_lateOnly || g.items.any((i) => i.late))
                  TaskGroup(
                    name: g.name,
                    icon: g.icon,
                    items: _lateOnly
                        ? g.items.where((i) => i.late).toList()
                        : g.items,
                  ),
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Text(tr('My tasks'), style: AppText.display(26)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _Counter(
                        value: items.length,
                        label: tr('Waiting for you'),
                        dark: true,
                        selected: !_lateOnly,
                        onTap: () => setState(() => _lateOnly = false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Counter(
                        value: late,
                        label: tr('Late'),
                        selected: _lateOnly,
                        onTap: () => setState(() => _lateOnly = !_lateOnly),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (shown.isEmpty)
                  EmptyState(
                    icon: Icons.task_alt_rounded,
                    title: tr('You are all caught up'),
                    message: tr('Nothing is waiting for your action.'),
                  ),
                for (final group in shown) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            group.name.toUpperCase(),
                            style: AppText.label(),
                          ),
                        ),
                        Text(
                          '${group.items.length}',
                          style: AppText.body(
                            12,
                            color: AppColors.muted,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final item in group.items) ...[
                    _TaskCard(item: item, onTap: () => _open(item)),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.value,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dark = false,
  });

  final int value;
  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? AppColors.espresso : AppColors.redSoft;
    final fg = dark ? AppColors.cream : AppColors.red;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected
                ? AppColors.gold
                : (dark ? AppColors.espresso : const Color(0xFFEBC3B2)),
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: AppText.display(
                    30,
                    color: fg,
                    weight: FontWeight.w600,
                  ),
                ),
                Text(
                  label,
                  style: AppText.body(
                    13,
                    color: dark ? AppColors.mutedOnDark : AppColors.red,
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

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.item, required this.onTap});

  final TaskItem item;
  final VoidCallback onTap;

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
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.kind.toUpperCase(),
                      style: AppText.label(color: AppColors.goldDark),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  item.late
                      ? StatusBadge.late(waitLabel(item.waitingDays))
                      : StatusBadge.ok(waitLabel(item.waitingDays)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                style: AppText.body(15, weight: FontWeight.w600),
              ),
              if (item.detail != null)
                Text(
                  item.detail!,
                  style: AppText.body(13, color: AppColors.muted),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    item.model == 'crm.lead'
                        ? tr('Open lead')
                        : tr('Open to approve'),
                    style: AppText.body(
                      13,
                      color: AppColors.goldDark,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.goldDark,
                    size: 18,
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
