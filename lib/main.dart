import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'app_info.dart';
import 'app_navigator.dart';
import 'features/auth/login_screen.dart';
import 'features/calls/call_log_messages.dart';
import 'features/inbox/notification_layer.dart';
import 'features/shell.dart';
import 'l10n/l10n.dart';
import 'state/session_controller.dart';
import 'state/customer_call_logger.dart';
import 'state/notification_center.dart';
import 'theme/app_theme.dart';

/// Start straight in demo mode: --dart-define=DEMO=true
const startInDemo = bool.fromEnvironment('DEMO');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  await L10n.load();
  final session = SessionController();
  if (startInDemo) {
    session.startDemo();
  } else {
    session.restore();
  }
  runApp(
    ChangeNotifierProvider.value(value: session, child: const MarginsCrmApp()),
  );
}

class MarginsCrmApp extends StatelessWidget {
  const MarginsCrmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: L10n.instance,
      builder: (context, _) => MaterialApp(
        title: appName,
        navigatorKey: appNavigator.key,
        navigatorObservers: [appNavigator],
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        locale: L10n.locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // the tabs, access and badges of the signed-in user, above the
        // navigator: pages pushed on top of the tabs (apps, lists) see them
        builder: (context, child) => Consumer<SessionController>(
          builder: (context, session, _) =>
              session.status != SessionStatus.signedIn ||
                  session.backend == null
              ? child!
              : ChangeNotifierProvider<ShellTabs>(
                  key: ObjectKey(session.backend),
                  create: (_) => ShellTabs()..load(session.backend!),
                  // logs the calls made from tickets and leads, also those
                  // the app was closed during
                  child: ChangeNotifierProvider<CustomerCallLogger>(
                    lazy: false,
                    create: (_) =>
                        CustomerCallLogger(session.backend!)..start(),
                    // the unread count, and the banner of a new notification
                    child: ChangeNotifierProvider<NotificationCenter>(
                      lazy: false,
                      create: (_) =>
                          NotificationCenter(session.backend!)..start(),
                      child: NotificationLayer(
                        child: CallLogMessages(child: child!),
                      ),
                    ),
                  ),
                ),
        ),
        // a language change rebuilds every screen with the new texts
        home: KeyedSubtree(
          key: ValueKey(L10n.language),
          child: Consumer<SessionController>(
            builder: (context, session, _) => switch (session.status) {
              SessionStatus.starting => const _Splash(),
              SessionStatus.unreachable => const UnreachableScreen(),
              SessionStatus.signedOut => const LoginScreen(),
              SessionStatus.awaitingOtp => const OtpScreen(),
              // a new backend (sign in, demo) rebuilds the whole shell
              SessionStatus.signedIn => AppShell(
                key: ObjectKey(session.backend),
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.espresso,
      body: Center(
        child: Image.asset(
          'assets/images/margins_wordmark_gold.png',
          width: 200,
          semanticLabel: 'Margins',
        ),
      ),
    );
  }
}
