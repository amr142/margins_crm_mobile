import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/crm_backend.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import 'home/home_screen.dart';
import 'leads/leads_screen.dart';
import 'apps/apps_screen.dart';
import 'tasks/tasks_screen.dart';
import 'units/units_screen.dart';
import '../l10n/l10n.dart';

/// Which bottom tab is shown; screens use it to jump to another tab.
class ShellTabs extends ChangeNotifier {
  int index = 0;

  /// Records waiting for the user, shown as a badge on the Tasks tab.
  int taskCount = 0;

  /// What the user's Odoo rights and menus open; null while loading.
  AppAccess? access;

  bool shows(int tab) => switch (tab) {
    leads => access?.leads ?? false,
    units => access?.units ?? false,
    apps => access?.requests ?? false,
    _ => true,
  };

  void go(int value) {
    if (value == index || !shows(value)) return;
    index = value;
    notifyListeners();
  }

  /// Loads the user's access, then the badges of the tabs he has.
  Future<void> load(CrmBackend backend) async {
    try {
      access = await backend.appAccess();
    } catch (_) {
      // the screens show the server's own errors
      access = AppAccess.all;
    }
    notifyListeners();
    loadTaskCount(backend);
    if (access!.requests) loadRequestCount(backend);
  }

  /// Records waiting for the user (his turn) in every app: the badge of the
  /// Apps tab, the counts of the app tiles and the Approvals inbox.
  List<RequestSummary> waiting = const [];
  int get requestCount => waiting.length;

  /// False until the waiting records are loaded once.
  bool waitingLoaded = false;

  void setWaiting(List<RequestSummary> list) {
    waiting = list;
    waitingLoaded = true;
    notifyListeners();
  }

  /// Records waiting for the user in [models].
  int waitingIn(Iterable<String> models) {
    final set = models.toSet();
    return waiting.where((r) => set.contains(r.model)).length;
  }

  Future<void> loadRequestCount(CrmBackend backend) async {
    try {
      setWaiting(await backend.requests());
    } catch (_) {
      // the badge is a hint; the Approvals screen shows errors
      waitingLoaded = true;
      notifyListeners();
    }
  }

  void setTaskCount(int value) {
    if (value == taskCount) return;
    taskCount = value;
    notifyListeners();
  }

  Future<void> loadTaskCount(CrmBackend backend) async {
    try {
      final groups = await backend.tasks();
      setTaskCount(groups.fold(0, (sum, group) => sum + group.items.length));
    } catch (_) {
      // the badge is a hint; the Tasks screen shows errors
    }
  }

  static const home = 0;
  static const leads = 1;
  static const units = 2;
  static const apps = 3;
  static const tasks = 4;
}

class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      // created above the navigator (main.dart), for every page
      value: context.read<ShellTabs>(),
      child: Consumer<ShellTabs>(
        builder: (context, tabs, _) {
          if (tabs.access == null) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(color: AppColors.gold),
              ),
            );
          }
          // only the tabs the user's Odoo rights and menus open
          final visible = [
            for (var tab = ShellTabs.home; tab <= ShellTabs.tasks; tab++)
              if (tabs.shows(tab)) tab,
          ];
          return _shell(tabs, visible);
        },
      ),
    );
  }

  Widget _shell(ShellTabs tabs, List<int> visible) {
    final destinations = <int, NavigationDestination>{
      ShellTabs.home: NavigationDestination(
        icon: const Icon(Icons.home_outlined),
        selectedIcon: const Icon(Icons.home_rounded),
        label: tr('Home'),
      ),
      ShellTabs.leads: NavigationDestination(
        icon: const Icon(Icons.people_outline_rounded),
        selectedIcon: const Icon(Icons.people_rounded),
        label: tr('Leads'),
      ),
      ShellTabs.units: NavigationDestination(
        icon: const Icon(Icons.apartment_outlined),
        selectedIcon: const Icon(Icons.apartment_rounded),
        label: tr('Units'),
      ),
      ShellTabs.apps: NavigationDestination(
        icon: Badge(
          isLabelVisible: tabs.requestCount > 0,
          label: Text('${tabs.requestCount}'),
          backgroundColor: AppColors.red,
          child: const Icon(Icons.apps_outlined),
        ),
        selectedIcon: Badge(
          isLabelVisible: tabs.requestCount > 0,
          label: Text('${tabs.requestCount}'),
          backgroundColor: AppColors.red,
          child: const Icon(Icons.apps_rounded),
        ),
        label: tr('Apps'),
      ),
      ShellTabs.tasks: NavigationDestination(
        icon: Badge(
          isLabelVisible: tabs.taskCount > 0,
          label: Text('${tabs.taskCount}'),
          backgroundColor: AppColors.red,
          child: const Icon(Icons.check_box_outlined),
        ),
        selectedIcon: Badge(
          isLabelVisible: tabs.taskCount > 0,
          label: Text('${tabs.taskCount}'),
          backgroundColor: AppColors.red,
          child: const Icon(Icons.check_box_rounded),
        ),
        label: tr('Tasks'),
      ),
    };
    return Scaffold(
      body: IndexedStack(
        index: tabs.index,
        children: [
          const HomeScreen(),
          // a tab the user may not open is not built at all
          tabs.shows(ShellTabs.leads)
              ? const LeadsScreen()
              : const SizedBox.shrink(),
          tabs.shows(ShellTabs.units)
              ? const UnitsScreen()
              : const SizedBox.shrink(),
          tabs.shows(ShellTabs.apps)
              ? const AppsScreen()
              : const SizedBox.shrink(),
          const TasksScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.goldSoft,
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => AppText.body(
              11,
              color: states.contains(WidgetState.selected)
                  ? AppColors.espresso
                  : AppColors.muted,
              weight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : FontWeight.w500,
            ),
          ),
          iconTheme: WidgetStateProperty.resolveWith(
            (states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? AppColors.espresso
                  : AppColors.muted,
            ),
          ),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: NavigationBar(
            selectedIndex: visible
                .indexOf(tabs.index)
                .clamp(0, visible.length - 1),
            onDestinationSelected: (i) => tabs.go(visible[i]),
            height: 68,
            destinations: [for (final tab in visible) destinations[tab]!],
          ),
        ),
      ),
    );
  }
}
