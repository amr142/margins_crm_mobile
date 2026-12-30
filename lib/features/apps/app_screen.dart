import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../state/favorite_menus.dart';
import '../../state/recent_records.dart';
import '../../widgets/common.dart';
import '../requests/request_detail_screen.dart';
import '../requests/requests_screen.dart';
import '../shell.dart';
import 'apps_screen.dart';
import 'model_screen.dart';

/// One ERP app (Finance, HR, Front desk...): its menu of models, like the
/// menu of an Odoo app, and what waits for the user in it.
class AppScreen extends StatelessWidget {
  const AppScreen({super.key, required this.family, required this.types});

  final RequestFamily family;
  final List<RequestType> types;

  Future<void> _open(BuildContext context, Widget page) async {
    final backend = backendOf(context);
    final tabs = context.read<ShellTabs>();
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => page));
    if (changed == true) await tabs.loadRequestCount(backend);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = context.watch<ShellTabs>();
    final (icon, background, foreground) = appStyle(family);
    final models = {for (final t in types) t.model};
    final waiting = [
      for (final r in tabs.waiting)
        if (models.contains(r.model)) r,
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: foreground, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tr(family.label), overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.gold,
        onRefresh: () => tabs.loadRequestCount(backendOf(context)),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SectionCard(
              title: tr('Menu'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final (index, type) in types.indexed) ...[
                  if (index > 0)
                    const Divider(height: 1, color: AppColors.line),
                  _MenuEntry(
                    type: type,
                    waiting: tabs.waitingIn([type.model]),
                    onTap: () => _open(context, ModelScreen(type: type)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Waiting for you').toUpperCase(),
                    style: AppText.label(),
                  ),
                ),
                if (waiting.isNotEmpty)
                  Text(
                    '${waiting.length}',
                    style: AppText.body(13, color: AppColors.red),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (!tabs.waitingLoaded)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.gold),
                ),
              )
            else if (waiting.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  tr('Nothing waits for you in this app.'),
                  style: AppText.body(14, color: AppColors.muted),
                ),
              )
            else
              for (final request in waiting.take(10)) ...[
                RequestCard(
                  request: request,
                  showWait: true,
                  onTap: () => _open(
                    context,
                    RequestQueueScreen.of(request, waiting.take(10).toList()),
                  ),
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

class _MenuEntry extends StatelessWidget {
  const _MenuEntry({
    required this.type,
    required this.waiting,
    required this.onTap,
  });

  final RequestType type;
  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: AppColors.goldSoft,
        child: Icon(
          requestIcon(type.icon),
          color: AppColors.goldText,
          size: 18,
        ),
      ),
      title: Text(
        tr(type.label),
        style: AppText.body(15, weight: FontWeight.w500),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FavoriteStar(model: type.model),
          if (waiting > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.redSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$waiting',
                style: AppText.body(
                  12,
                  color: AppColors.red,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    );
  }
}

/// The star of a menu: puts it among the favorites of the Apps tab.
class FavoriteStar extends StatelessWidget {
  const FavoriteStar({super.key, required this.model, this.color});

  final String model;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final user = backendOf(context).user;
    final favorites = FavoriteMenus.of(recentScope(user.id, user.login));
    return ListenableBuilder(
      listenable: favorites,
      builder: (context, _) {
        final on = favorites.contains(model);
        return IconButton(
          tooltip: on ? tr('Remove from favorites') : tr('Add to favorites'),
          isSelected: on,
          onPressed: () => favorites.toggle(model),
          icon: Icon(
            on ? Icons.star_rounded : Icons.star_outline_rounded,
            color: on ? AppColors.gold : (color ?? AppColors.muted),
          ),
        );
      },
    );
  }
}
