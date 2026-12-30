import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/phone/phone_call_log.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../state/customer_call_logger.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../calls/call_sheets.dart';
import 'add_action_screen.dart';

/// Calls a lead. The call is logged in Odoo with its time and duration, then,
/// when the user comes back to the app, he is offered to record its result
/// with Add action (activity type "Call" pre-selected).
mixin CallLogPrompt<T extends StatefulWidget> on State<T> {
  _ReturnObserver? _observer;
  PendingCall? _called;
  String _calledName = '';
  Future<LeadAccess>? _calledAccess;
  bool _dialing = false;

  /// Called after an action was recorded (e.g. to reload the screen).
  void onCallLogged() {}

  Future<void> callAndOfferLog({
    required int leadId,
    required String name,
    required String? phone,
  }) async {
    if (_dialing) return;
    final number = dialableNumbers(phone).firstOrNull;
    if (number == null) {
      await callNumber(context, phone);
      return;
    }
    _dialing = true;
    try {
      _calledName = name;
      // only users with Odoo's Add Action button are offered to use it
      _calledAccess = backendOf(context)
          .leadAccess(leadId)
          .catchError((_) => LeadAccess.none);
      _observer ??= _ReturnObserver(_onReturn)..attach();
      final call = await callAndLog(
        context,
        model: 'crm.lead',
        id: leadId,
        number: number,
        onDialing: (call) {
          _called = call;
          _observer!.armed = true;
        },
      );
      if (call == null) {
        _called = null;
        _observer!.armed = false;
      }
    } finally {
      _dialing = false;
    }
  }

  Future<void> _onReturn() async {
    final call = _called;
    if (call == null || !mounted) return;
    _called = null;
    final name = _calledName;
    final access = _calledAccess;
    final logger = context.read<CustomerCallLogger>();
    // first the call itself: read from the phone, or told by the user
    await logger.looked;
    if (!mounted) return;
    await confirmCalls(context, logger, call.model, call.recordId);
    if (!mounted || _called != null) return;
    final result = logger.resultOf(call);
    // he said he did not call
    if (result == null && !logger.isPending(call)) return;
    if (!(await (access ?? Future.value(LeadAccess.none))).addAction) return;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _offer(call.recordId, name, result);
    // allowed in the phone's settings, or not, while the offer was open
    if (mounted) {
      await confirmCalls(context, logger, call.model, call.recordId);
    }
  }

  Future<void> _offer(int leadId, String name, LoggedCall? call) async {
    final log = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: call == null
                    ? tr('Log this call?')
                    : tr('Add the result of the call?'),
                subtitle: name,
              ),
              const SizedBox(height: 8),
              if (call != null) ...[
                Text(
                  call.answered
                      ? tr('Answered · {duration}', {
                          'duration': formatCallTime(call.seconds),
                        })
                      : tr('No answer'),
                  style: AppText.body(
                    14,
                    color: call.answered ? AppColors.green : AppColors.red,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Text(
                tr(
                  'Record the result now so your manager and the next action stay up to date.',
                ),
                style: AppText.body(14, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                icon: const Icon(Icons.edit_note_rounded),
                onPressed: () => Navigator.pop(context, true),
                label: Text(
                  call == null ? tr('Log the call') : tr('Add the result'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Not now')),
              ),
            ],
          ),
        ),
      ),
    );
    if (log != true || !mounted) return;
    final backend = backendOf(context);
    try {
      final lead = await backend.lead(leadId);
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => AddActionScreen(lead: lead, preferCall: true),
        ),
      );
      if (saved == true && mounted) onCallLogged();
    } catch (error) {
      if (mounted) handleError(context, error);
    }
  }

  @override
  void dispose() {
    _observer?.detach();
    super.dispose();
  }
}

/// Fires once when the app comes back after really leaving (dialer opened),
/// not after a short system popup.
class _ReturnObserver with WidgetsBindingObserver {
  _ReturnObserver(this.onReturn);

  final VoidCallback onReturn;
  bool armed = false;
  bool _left = false;

  void attach() => WidgetsBinding.instance.addObserver(this);

  void detach() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!armed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _left = true;
    } else if (state == AppLifecycleState.resumed && _left) {
      armed = false;
      _left = false;
      onReturn();
    }
  }
}
