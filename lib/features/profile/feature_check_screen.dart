import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_info.dart';
import '../../data/crm_backend.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'feature_checks.dart';

/// Runs every feature of the app against the connected Odoo, reading only:
/// lists, details, buttons, wizard options (opened without saving), reports.
/// Nothing is created, approved or changed.
class FeatureCheckScreen extends StatefulWidget {
  const FeatureCheckScreen({super.key});

  @override
  State<FeatureCheckScreen> createState() => _FeatureCheckScreenState();
}

class _FeatureCheckScreenState extends State<FeatureCheckScreen> {
  late final CrmBackend _backend = backendOf(context);
  late final FeatureChecks _runner = FeatureChecks(_backend);
  List<FeatureCheck> get _checks => _runner.checks;
  bool _running = false;

  Future<void> _runAll() async {
    describeError = (error, _) => errorText(error);
    setState(() {
      _running = true;
      for (final check in _checks) {
        check.result = CheckResult.waiting;
        check.detail = '';
      }
    });
    for (final check in _checks) {
      if (!mounted) return;
      setState(() => check.result = CheckResult.running);
      await _runner.runCheck(check);
      if (!mounted) return;
      setState(() {});
    }
    if (mounted) setState(() => _running = false);
  }

  String get _report => _runner.report(
    '$appName feature check · ${_backend.user.name} · ${DateTime.now()}',
  );

  @override
  Widget build(BuildContext context) {
    final done = _checks.where((c) => c.result == CheckResult.ok).length;
    final failed = _checks.where((c) => c.result == CheckResult.failed).length;
    final finished = _checks.every(
      (c) => c.result != CheckResult.waiting && c.result != CheckResult.running,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Feature check')),
        actions: [
          if (finished)
            IconButton(
              tooltip: tr('Copy the results'),
              icon: const Icon(Icons.copy_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _report));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(tr('Results copied'))));
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            tr(
              'Checks every feature against your Odoo with your account. It only reads: nothing is created, approved or changed.',
            ),
            style: AppText.body(13, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: _running
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.espresso,
                    ),
                  )
                : const Icon(Icons.play_arrow_rounded),
            onPressed: _running ? null : _runAll,
            label: Text(_running ? tr('Checking…') : tr('Run the check')),
          ),
          if (finished) ...[
            const SizedBox(height: 12),
            Text(
              failed == 0
                  ? tr('{done} of {total} checks passed', {
                      'done': done,
                      'total': _checks.length,
                    })
                  : tr('{failed} checks failed', {'failed': failed}),
              style: AppText.display(
                18,
                color: failed == 0 ? AppColors.green : AppColors.red,
              ),
            ),
          ],
          for (final area in {for (final c in _checks) c.area}) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
              child: Text(tr(area).toUpperCase(), style: AppText.label()),
            ),
            for (final check in _checks.where((c) => c.area == area))
              _CheckTile(check: check),
          ],
        ],
      ),
    );
  }
}

class _CheckTile extends StatelessWidget {
  const _CheckTile({required this.check});

  final FeatureCheck check;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (check.result) {
      CheckResult.ok => (Icons.check_circle_rounded, AppColors.green),
      CheckResult.failed => (Icons.error_rounded, AppColors.red),
      CheckResult.skipped => (
        Icons.remove_circle_outline_rounded,
        AppColors.grey,
      ),
      CheckResult.running => (Icons.hourglass_top_rounded, AppColors.gold),
      CheckResult.waiting => (
        Icons.radio_button_unchecked_rounded,
        AppColors.line,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(check.name), style: AppText.body(14)),
                if (check.detail.isNotEmpty)
                  Text(
                    check.detail,
                    style: AppText.body(
                      12,
                      color: check.result == CheckResult.failed
                          ? AppColors.red
                          : AppColors.muted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
