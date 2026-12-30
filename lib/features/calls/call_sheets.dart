import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../state/customer_call_logger.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';

/// A number inside an Arabic text keeps its "+" on the left.
String leftToRight(String number) => '\u2066$number\u2069';

/// Opens the dialer for a customer's number; [CustomerCallLogger] logs the
/// call on the record when the user is back. Null: nothing was called.
///
/// [onDialing] runs just before the dialer opens.
Future<PendingCall?> callAndLog(
  BuildContext context, {
  required String model,
  required int id,
  required String number,
  void Function(PendingCall call)? onDialing,
}) async {
  final logger = Provider.of<CustomerCallLogger?>(context, listen: false);
  if (logger == null) {
    await callNumber(context, number);
    return null;
  }
  if (await logger.shouldAskPermission()) {
    if (!context.mounted) return null;
    final allow = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      builder: (_) => const _PermissionSheet(),
    );
    // closed without an answer: nothing is called
    if (allow == null) return null;
    if (allow) await logger.phone.request();
  }
  final call = await logger.dialing(model, id, number);
  if (context.mounted) {
    onDialing?.call(call);
    if (await callNumber(context, number)) return call;
  }
  await logger.cancelled(call);
  return null;
}

/// The phone did not tell the duration of calls of this record: the user does.
/// Asked once, also when several parts of the page want to ask.
Future<void> confirmCalls(
  BuildContext context,
  CustomerCallLogger logger,
  String model,
  int id,
) {
  if (logger.asking case final asking?) return asking;
  if (logger.nextToConfirm(model, id) == null ||
      !(ModalRoute.of(context)?.isCurrent ?? true)) {
    return Future.value();
  }
  return logger.asking = _confirmCalls(context, logger, model, id);
}

Future<void> _confirmCalls(
  BuildContext context,
  CustomerCallLogger logger,
  String model,
  int id,
) async {
  try {
    while (true) {
      final call = logger.nextToConfirm(model, id);
      if (call == null || !context.mounted) return;
      final answer = await showModalBottomSheet<_CallAnswer>(
        context: context,
        isScrollControlled: true,
        // a tap outside must not lose the call
        isDismissible: false,
        enableDrag: false,
        backgroundColor: AppColors.cream,
        builder: (_) => PopScope(
          canPop: false,
          child: _ConfirmCallSheet(
            number: call.number,
            away: logger.awayFor(call),
            canRead: logger.phone.supported,
          ),
        ),
      );
      if (answer == null) return;
      if (answer.readFromPhone) {
        if (await logger.phone.request()) {
          await logger.check();
        } else {
          // refused for good: only the phone's settings can allow it
          await logger.phone.openSettings();
        }
        return;
      }
      await logger.confirm(
        call,
        answered: answer.answered,
        seconds: answer.seconds,
      );
    }
  } finally {
    logger.asking = null;
  }
}

/// Why the app asks to read the call log, before Android's own dialog.
class _PermissionSheet extends StatelessWidget {
  const _PermissionSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title: tr('Log your calls automatically?')),
            const SizedBox(height: 8),
            Text(
              tr(
                'When you call the customer from a ticket or a lead, the app reads the time and duration of that call from your phone and saves them in Odoo. Your other calls are not read.',
              ),
              style: AppText.body(14, color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              icon: const Icon(Icons.call_rounded),
              onPressed: () => Navigator.pop(context, true),
              label: Text(tr('Allow and call')),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Call without it')),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the user said about a call; [answered] null: he did not call.
class _CallAnswer {
  const _CallAnswer({
    this.answered,
    this.seconds = 0,
    this.readFromPhone = false,
  });

  final bool? answered;
  final int seconds;
  final bool readFromPhone;
}

class _ConfirmCallSheet extends StatefulWidget {
  const _ConfirmCallSheet({
    required this.number,
    required this.away,
    required this.canRead,
  });

  final String number;
  final Duration? away;

  /// Android: the user may still allow the call log.
  final bool canRead;

  @override
  State<_ConfirmCallSheet> createState() => _ConfirmCallSheetState();
}

class _ConfirmCallSheetState extends State<_ConfirmCallSheet> {
  bool _answered = true;
  String? _error;
  late final TextEditingController _minutes;
  late final TextEditingController _seconds;

  @override
  void initState() {
    super.initState();
    // the time away from the app, when it can be the call's
    final away = widget.away;
    final known = away != null && away < const Duration(hours: 2);
    _minutes = TextEditingController(text: known ? '${away.inMinutes}' : '');
    _seconds = TextEditingController(
      text: known ? '${away.inSeconds % 60}' : '',
    );
  }

  @override
  void dispose() {
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _save() {
    final seconds =
        (int.tryParse(_minutes.text) ?? 0) * 60 +
        (int.tryParse(_seconds.text) ?? 0);
    if (_answered && (seconds <= 0 || seconds > 24 * 3600)) {
      setState(() => _error = tr('Enter the duration of the call.'));
      return;
    }
    Navigator.pop(context, _CallAnswer(answered: _answered, seconds: seconds));
  }

  Widget _number(TextEditingController controller, String label) => Expanded(
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9]')),
        LengthLimitingTextInputFormatter(3),
      ],
      decoration: InputDecoration(
        labelText: label,
        fillColor: AppColors.surface,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              title: tr('How did the call go?'),
              subtitle: leftToRight(widget.number),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Pill(
                  label: tr('Answered'),
                  selected: _answered,
                  onTap: () => setState(() => _answered = true),
                ),
                const SizedBox(width: 8),
                Pill(
                  label: tr('No answer'),
                  selected: !_answered,
                  onTap: () => setState(() => _answered = false),
                ),
              ],
            ),
            if (_answered) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  _number(_minutes, tr('Minutes')),
                  const SizedBox(width: 10),
                  _number(_seconds, tr('Seconds')),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _error ??
                    (widget.canRead
                        ? tr(
                            'Check the duration: the app is not allowed to read your call log.',
                          )
                        : tr(
                            'Check the duration: the app cannot read it from this phone.',
                          )),
                style: AppText.body(
                  13,
                  color: _error == null ? AppColors.muted : AppColors.red,
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(onPressed: _save, child: Text(tr('Save the call'))),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context, const _CallAnswer()),
              child: Text(tr('I did not call')),
            ),
            if (widget.canRead)
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  const _CallAnswer(readFromPhone: true),
                ),
                child: Text(tr('Allow and read it from the phone')),
              ),
          ],
        ),
      ),
    );
  }
}
