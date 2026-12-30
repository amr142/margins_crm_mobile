import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../data/request_types.dart';
import '../../l10n/l10n.dart';
import '../../state/notification_center.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../forms/open_record.dart';
import '../requests/requests_screen.dart';

/// The first line of a message: what it says, or what it is about.
String noticeTitle(InboxMessage message) =>
    message.title ??
    message.recordName ??
    message.subject ??
    switch (message.notice) {
      NoticeKind.assigned => tr('Assigned to you'),
      NoticeKind.approval => tr('Waiting for your approval'),
      NoticeKind.activity => tr('Planned activity'),
      _ => tr('New message'),
    };

/// The icon of a kind of notification; [many]: of several together.
class NoticeIcon extends StatelessWidget {
  const NoticeIcon({super.key, required this.kind, this.many = false});

  final NoticeKind? kind;
  final bool many;

  @override
  Widget build(BuildContext context) {
    final (icon, back, front) = many
        ? (
            Icons.notifications_active_rounded,
            AppColors.goldSoft,
            AppColors.goldText,
          )
        : switch (kind) {
            NoticeKind.assigned => (
              Icons.assignment_ind_rounded,
              AppColors.blueSoft,
              AppColors.blue,
            ),
            NoticeKind.approval => (
              Icons.fact_check_rounded,
              AppColors.amberSoft,
              AppColors.amber,
            ),
            NoticeKind.activity => (
              Icons.event_rounded,
              AppColors.greenSoft,
              AppColors.green,
            ),
            _ => (
              Icons.chat_bubble_rounded,
              AppColors.goldSoft,
              AppColors.goldText,
            ),
          };
    return CircleAvatar(
      radius: 19,
      backgroundColor: back,
      child: Icon(icon, size: 20, color: front),
    );
  }
}

/// The user's inbox: records assigned to him, requests waiting for his
/// approval, mentions, messages on the documents he follows. A tap opens the
/// record in the app and marks the message read.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  static const routeName = 'inbox';

  static Route<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: routeName),
    builder: (_) => const InboxScreen(),
  );

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  bool _unread = true;
  late Future<List<InboxMessage>> _messages = _fetch();

  /// Marked read since the list was loaded: no longer in the Unread list.
  final _read = <Object>{};

  late final NotificationCenter _center;
  int _arrivals = 0;

  @override
  void initState() {
    super.initState();
    _center = context.read<NotificationCenter>()..addListener(_onCenter);
    _arrivals = _center.arrivals;
  }

  @override
  void dispose() {
    _center.removeListener(_onCenter);
    super.dispose();
  }

  /// Something new arrived while the list is open.
  void _onCenter() {
    if (_arrivals == _center.arrivals) return;
    _arrivals = _center.arrivals;
    if (_unread) _refresh();
  }

  Future<List<InboxMessage>> _fetch() =>
      backendOf(context).inbox(unread: _unread);

  Future<void> _reload() async {
    setState(() {
      _read.clear();
      _messages = _fetch();
    });
    await _messages.then((_) {}, onError: (_) {});
    _center.check();
  }

  /// Loads the list again behind the one on the screen, which stays when
  /// that fails.
  Future<void> _refresh() async {
    final unread = _unread;
    final List<InboxMessage> messages;
    try {
      messages = await _fetch();
    } catch (_) {
      return;
    }
    if (!mounted || unread != _unread) return;
    setState(() {
      _read.clear();
      _messages = Future.value(messages);
    });
  }

  void _show(bool unread) {
    if (unread == _unread) return;
    _unread = unread;
    _reload();
  }

  Future<void> _markRead(InboxMessage message) async {
    setState(() => _read.add(message.key));
    try {
      await _center.markRead(message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _read.remove(message.key));
      handleError(context, error);
    }
  }

  Future<void> _markAll() async {
    final ok = await runAction(
      context,
      _center.markAllRead,
      success: tr('All messages marked as read'),
    );
    if (ok && mounted) _reload();
  }

  Future<void> _open(InboxMessage message) async {
    if (_unread && !_read.contains(message.key)) _markRead(message);
    if (message.model == null || message.resId == null) {
      // a message about no record: all of it here
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.cream,
        builder: (_) => _MessageSheet(message: message),
      );
      return;
    }
    await openRecord(
      context,
      message.model!,
      message.resId!,
      title: message.recordName ?? '',
    );
    // the page read the other messages of the record too
    if (mounted && _unread && message.notice != null) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Inbox')),
        actions: [
          if (_unread)
            IconButton(
              tooltip: tr('Mark all as read'),
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _markAll,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Pill(
                    label: tr('Unread'),
                    selected: _unread,
                    onTap: () => _show(true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pill(
                    label: tr('History'),
                    selected: !_unread,
                    onTap: () => _show(false),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.gold,
              onRefresh: _reload,
              child: AsyncBody<List<InboxMessage>>(
                future: _messages,
                onRetry: _reload,
                loading: const SkeletonList(),
                builder: (context, all) {
                  final messages = [
                    for (final m in all)
                      if (!_unread || !_read.contains(m.key)) m,
                  ];
                  if (messages.isEmpty) {
                    return ListView(
                      children: [
                        EmptyState(
                          icon: Icons.mark_email_read_outlined,
                          title: _unread
                              ? tr('No unread messages')
                              : tr('No messages yet'),
                          message: _unread
                              ? tr(
                                  'New assignments, requests waiting for you and messages appear here.',
                                )
                              : null,
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    itemCount: messages.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final message = messages[i];
                      final card = _MessageCard(
                        message: message,
                        unread: _unread,
                        onTap: () => _open(message),
                        onMarkRead: _unread ? () => _markRead(message) : null,
                      );
                      if (!_unread) return card;
                      // swipe: read
                      return Dismissible(
                        key: ValueKey(message.key),
                        background: const _SwipeRead(),
                        secondaryBackground: const _SwipeRead(end: true),
                        onDismissed: (_) => _markRead(message),
                        child: card,
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _initials(String? name) {
  final words = (name ?? '').trim().split(RegExp(r'\s+'));
  final letters = [
    for (final w in words.take(2))
      if (w.isNotEmpty) w.characters.first,
  ];
  return letters.isEmpty ? '?' : letters.join().toUpperCase();
}

/// "5 min", "3 h", "Yesterday", "12 Nov".
String _when(DateTime date) {
  final now = DateTime.now();
  final minutes = now.difference(date).inMinutes;
  if (minutes < 1) return tr('Now');
  if (minutes < 60) return tr('{minutes} min', {'minutes': minutes});
  if (minutes < 24 * 60 && now.day == date.day) {
    return tr('{hours} h', {'hours': minutes ~/ 60});
  }
  return sinceLabel(date) == tr('Yesterday')
      ? tr('Yesterday')
      : formatShortDay(date);
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.message,
    required this.unread,
    required this.onTap,
    this.onMarkRead,
  });

  final InboxMessage message;
  final bool unread;
  final VoidCallback onTap;
  final VoidCallback? onMarkRead;

  @override
  Widget build(BuildContext context) {
    final model = message.model;
    final type = model == null ? null : requestTypeOf(model);
    // a notification: its title, then the record's type and who made it;
    // a message of Discuss: its author, then the record
    final notice = message.notice;
    final about = [
      if (type != null) requestTypeLabel(model!).$1,
      if (model == 'crm.lead') tr('Lead'),
      if (notice == null)
        ?message.recordName ?? message.subject
      else
        ?message.author,
    ].join(' · ');
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: unread
              ? AppColors.gold.withValues(alpha: 0.5)
              : AppColors.line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 6, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notice != null)
                NoticeIcon(kind: notice)
              else
                CircleAvatar(
                  radius: 19,
                  backgroundColor: AppColors.goldSoft,
                  child: Text(
                    _initials(message.author),
                    style: AppText.body(
                      13,
                      color: AppColors.goldText,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: UserText(
                            notice == null
                                ? message.author ?? 'Odoo'
                                : noticeTitle(message),
                            besideTheApps: true,
                            maxLines: notice == null ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body(14.5, weight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _when(message.date),
                          style: AppText.body(12, color: AppColors.muted),
                        ),
                      ],
                    ),
                    if (about.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        about,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(
                          12.5,
                          color: AppColors.goldDark,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (message.body.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      UserText(
                        message.body,
                        besideTheApps: notice != null,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(14, height: 1.35),
                      ),
                    ],
                    if (message.attachments > 0) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.attach_file_rounded,
                            size: 15,
                            color: AppColors.muted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            message.attachments == 1
                                ? tr('1 file')
                                : tr('{count} files', {
                                    'count': message.attachments,
                                  }),
                            style: AppText.body(12, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (onMarkRead != null)
                IconButton(
                  tooltip: tr('Mark as read'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.check_rounded, color: AppColors.muted),
                  onPressed: onMarkRead,
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwipeRead extends StatelessWidget {
  const _SwipeRead({this.end = false});

  final bool end;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.greenSoft,
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    alignment: end
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.done_rounded, color: AppColors.green),
        const SizedBox(width: 6),
        Text(
          tr('Read'),
          style: AppText.body(
            13,
            color: AppColors.green,
            weight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// A message about no record, read in full.
class _MessageSheet extends StatelessWidget {
  const _MessageSheet({required this.message});

  final InboxMessage message;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(
            title: message.title ?? message.subject ?? message.author ?? 'Odoo',
            subtitle: [
              if (message.title != null || message.subject != null)
                ?message.author,
              formatDateTime(message.date),
            ].join(' · '),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.55,
            ),
            child: SingleChildScrollView(
              child: SizedBox(
                width: double.infinity,
                child: SelectableText(
                  message.body,
                  textDirection: textDirectionOf(
                    message.body,
                    null,
                    Directionality.of(context),
                  ),
                  style: AppText.body(15, height: 1.45),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
