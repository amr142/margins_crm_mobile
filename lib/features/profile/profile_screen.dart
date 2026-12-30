import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_info.dart';
import '../../l10n/l10n.dart';
import '../../state/session_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../reports/reports_screen.dart';
import 'feature_check_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  /// Back to Home first: every screen is rebuilt in the new language.
  void _switchLanguage(BuildContext context, AppLanguage language) {
    if (language == L10n.language) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    L10n.instance.set(language);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<SessionController>();
    final backend = session.backend!;
    final user = backend.user;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: AppColors.espresso,
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + 8,
              16,
              28,
            ),
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: RoundIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: tr('Back'),
                    dark: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                CircleAvatar(
                  radius: 38,
                  backgroundColor: AppColors.gold,
                  child: Text(
                    user.initials,
                    style: AppText.display(
                      26,
                      color: AppColors.espresso,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  user.name,
                  style: AppText.display(24, color: AppColors.cream),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (user.login.isNotEmpty) user.login,
                    user.companyName,
                  ].whereType<String>().join(' · '),
                  style: AppText.body(13, color: AppColors.mutedOnDark),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: tr('Language'),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Pill(
                            label: 'English',
                            selected: !L10n.isArabic,
                            onTap: () =>
                                _switchLanguage(context, AppLanguage.en),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Pill(
                            label: 'العربية',
                            selected: L10n.isArabic,
                            onTap: () =>
                                _switchLanguage(context, AppLanguage.ar),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SectionCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.insights_rounded,
                        color: AppColors.goldDark,
                      ),
                      title: Text(
                        tr('Reports'),
                        style: AppText.body(15, weight: FontWeight.w500),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ReportsScreen(),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.fact_check_outlined,
                        color: AppColors.goldDark,
                      ),
                      title: Text(
                        tr('Feature check'),
                        style: AppText.body(15, weight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        tr('Test every feature with your account (read only)'),
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const FeatureCheckScreen(),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.privacy_tip_outlined,
                        color: AppColors.goldDark,
                      ),
                      title: Text(
                        tr('Privacy policy'),
                        style: AppText.body(15, weight: FontWeight.w500),
                      ),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                      onTap: () => openPrivacyPolicy(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: tr('Connection'),
                  children: [
                    InfoRow(
                      tr('Server'),
                      backend.isDemo ? tr('Demo data') : session.serverUrl,
                    ),
                    InfoRow(
                      tr('Database'),
                      backend.isDemo || session.database.isEmpty
                          ? '-'
                          : session.database,
                    ),
                    InfoRow(tr('App version'), appVersion, last: true),
                  ],
                ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  icon: const Icon(Icons.logout_rounded),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: const BorderSide(color: AppColors.red),
                  ),
                  label: Text(
                    backend.isDemo ? tr('Leave the demo') : tr('Sign out'),
                  ),
                  onPressed: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    session.signOut();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
