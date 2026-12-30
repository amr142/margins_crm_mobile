import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../state/customer_call_logger.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import 'call_sheets.dart';

/// The customer's numbers of a ticket or a lead, to call him, and the last
/// calls. A call made here is logged in Odoo with its time and duration
/// ([CustomerCallLogger]).
class CustomerCallsCard extends StatefulWidget {
  const CustomerCallsCard({
    super.key,
    required this.model,
    required this.id,
    this.onLogged,
    this.onCall,
  });

  final String model;
  final int id;

  /// A call of this record was saved in Odoo.
  final VoidCallback? onLogged;

  /// Calls the number in place of [callAndLog].
  final Future<void> Function(String number)? onCall;

  @override
  State<CustomerCallsCard> createState() => _CustomerCallsCardState();
}

class _CustomerCallsCardState extends State<CustomerCallsCard> {
  late Future<CustomerCalls> _data = _load();
  CustomerCallLogger? _logger;
  int _saved = 0;
  bool _dialing = false;

  Future<CustomerCalls> _load() =>
      backendOf(context).customerCalls(widget.model, widget.id);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final logger = Provider.of<CustomerCallLogger?>(context, listen: false);
    if (identical(logger, _logger)) return;
    _logger?.removeListener(_onLogger);
    _logger = logger?..addListener(_onLogger);
    _saved = logger?.savedCount ?? 0;
    // a call left to confirm when the page was closed
    WidgetsBinding.instance.addPostFrameCallback((_) => _askAboutCall());
  }

  @override
  void dispose() {
    _logger?.removeListener(_onLogger);
    super.dispose();
  }

  bool _isMine(LoggedCall call) =>
      call.model == widget.model && call.recordId == widget.id;

  void _onLogger() {
    final logger = _logger;
    if (logger == null || !mounted) return;
    final saved = logger.savedCount != _saved && logger.lastSaved.any(_isMine);
    setState(() {
      _saved = logger.savedCount;
      if (saved) _data = _load();
    });
    if (saved) widget.onLogged?.call();
    _askAboutCall();
  }

  Future<void> _call(String number) async {
    if (_dialing) return;
    _dialing = true;
    try {
      final onCall = widget.onCall;
      if (onCall != null) {
        await onCall(number);
      } else {
        await callAndLog(
          context,
          model: widget.model,
          id: widget.id,
          number: number,
        );
      }
    } finally {
      _dialing = false;
    }
  }

  void _askAboutCall() {
    final logger = _logger;
    if (logger == null || !mounted) return;
    confirmCalls(context, logger, widget.model, widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final waiting = [...?_logger?.outbox.where(_isMine)].length;
    return SectionCard(
      title: tr('Customer number'),
      children: [
        FutureBuilder<CustomerCalls>(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      errorText(snapshot.error!),
                      style: AppText.body(13, color: AppColors.muted),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _data = _load();
                    }),
                    child: Text(tr('Try again')),
                  ),
                ],
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(
                  color: AppColors.gold,
                  backgroundColor: AppColors.lineSoft,
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.numbers.isEmpty)
                  Text(
                    tr('No customer number yet.'),
                    style: AppText.body(14, color: AppColors.muted),
                  ),
                for (final (kind, number) in data.numbers)
                  _NumberRow(
                    kind: kind,
                    number: number,
                    onCall: () => _call(number),
                  ),
                if (data.numbers.isNotEmpty || data.count > 0) ...[
                  const Divider(height: 20, color: AppColors.lineSoft),
                  Text(
                    data.count == 0
                        ? tr('No calls logged yet.')
                        : tr('Calls logged: {count} · Talk time: {duration}', {
                            'count': data.count,
                            'duration': formatCallTime(data.totalSeconds),
                          }),
                    style: AppText.body(13, color: AppColors.muted),
                  ),
                ],
                for (final call in data.calls.take(3)) _CallRow(call),
              ],
            );
          },
        ),
        if (waiting > 0)
          Row(
            children: [
              const Icon(
                Icons.cloud_upload_outlined,
                size: 18,
                color: AppColors.amber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Calls waiting to be sent to Odoo: {count}', {
                    'count': waiting,
                  }),
                  style: AppText.body(13, color: AppColors.amber),
                ),
              ),
              TextButton(
                onPressed: () => _logger?.send(),
                child: Text(tr('Send now')),
              ),
            ],
          ),
      ],
    );
  }
}

class _NumberRow extends StatelessWidget {
  const _NumberRow({
    required this.kind,
    required this.number,
    required this.onCall,
  });

  final NumberKind kind;
  final String number;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              // a long press copies the number
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: number));
                HapticFeedback.selectionClick();
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        tr('{number} copied', {'number': leftToRight(number)}),
                      ),
                    ),
                  );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // on one line, with large text too
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      number,
                      maxLines: 1,
                      // a number reads left to right in Arabic too
                      textDirection: TextDirection.ltr,
                      style: AppText.body(17, weight: FontWeight.w600),
                    ),
                  ),
                  Text(switch (kind) {
                    NumberKind.ticket => tr('On the ticket'),
                    NumberKind.lead => tr('On the lead'),
                    NumberKind.phone2 => tr('Phone 2'),
                    NumberKind.phone3 => tr('Phone 3'),
                    NumberKind.mobile => tr('Mobile'),
                    NumberKind.phone => tr('Phone'),
                  }, style: AppText.body(12, color: AppColors.muted)),
                ],
              ),
            ),
          ),
          IconButton.outlined(
            tooltip: tr('WhatsApp'),
            icon: const Icon(Icons.chat_outlined, size: 20),
            onPressed: () => openWhatsApp(context, number),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            // the app's buttons take the whole width by default
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            icon: const Icon(Icons.call_rounded, size: 18),
            onPressed: onCall,
            label: Text(tr('Call')),
          ),
        ],
      ),
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow(this.call);

  final LoggedCall call;

  @override
  Widget build(BuildContext context) {
    final when = appDateFormat('d MMM, HH:mm').format(call.start);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(
            call.answered
                ? Icons.call_made_rounded
                : Icons.call_missed_outgoing_rounded,
            size: 18,
            color: call.answered ? AppColors.green : AppColors.red,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when, style: AppText.body(13)),
                if (call.user case final user?)
                  Text(
                    user,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(12, color: AppColors.muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            call.answered
                ? tr('Answered · {duration}', {
                    'duration': formatCallTime(call.seconds),
                  })
                : tr('No answer'),
            style: AppText.body(
              13,
              color: call.answered ? AppColors.green : AppColors.red,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
