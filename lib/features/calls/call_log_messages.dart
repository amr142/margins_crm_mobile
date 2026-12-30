import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../state/customer_call_logger.dart';

/// Tells the user that his call was logged in Odoo, or refused, on whatever
/// page he is.
class CallLogMessages extends StatefulWidget {
  const CallLogMessages({super.key, required this.child});

  final Widget child;

  @override
  State<CallLogMessages> createState() => _CallLogMessagesState();
}

class _CallLogMessagesState extends State<CallLogMessages> {
  CustomerCallLogger? _logger;
  int _saved = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final logger = context.read<CustomerCallLogger>();
    if (identical(logger, _logger)) return;
    _logger?.removeListener(_onLogger);
    _logger = logger..addListener(_onLogger);
    _saved = logger.savedCount;
  }

  @override
  void dispose() {
    _logger?.removeListener(_onLogger);
    super.dispose();
  }

  void _onLogger() {
    final logger = _logger;
    if (logger == null || !mounted) return;
    if (logger.takeError() case final error?) _show(error);
    if (logger.savedCount == _saved) return;
    _saved = logger.savedCount;
    final call = logger.lastSaved.lastOrNull;
    if (call == null) return;
    _show(
      call.answered
          ? tr('Call logged in Odoo: {duration}', {
              'duration': formatCallTime(call.seconds),
            })
          : tr('Call logged in Odoo: no answer'),
    );
  }

  void _show(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => widget.child;
}
