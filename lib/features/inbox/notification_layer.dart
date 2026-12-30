import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_navigator.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../state/notification_center.dart';
import '../../state/session_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../shell.dart';
import 'inbox_screen.dart';

/// Above every page of the signed-in user: the banner of a notification that
/// just arrived. It waits while a sheet or a dialog is open.
class NotificationLayer extends StatefulWidget {
  const NotificationLayer({super.key, required this.child});

  final Widget child;

  /// How long a banner stays when the user does nothing.
  static const stays = Duration(seconds: 8);

  @override
  State<NotificationLayer> createState() => _NotificationLayerState();
}

class _NotificationLayerState extends State<NotificationLayer> {
  late final NotificationCenter _center;
  late final ShellTabs _tabs;

  @override
  void initState() {
    super.initState();
    _center = context.read<NotificationCenter>()..addListener(_onChange);
    _tabs = context.read<ShellTabs>()..addListener(_onTabs);
    appNavigator.addListener(_onChange);
    _onTabs();
  }

  @override
  void dispose() {
    appNavigator
      ..removeListener(_onChange)
      ..gone(this);
    _center.removeListener(_onChange);
    _tabs.removeListener(_onTabs);
    super.dispose();
  }

  /// His rights are known: records can be opened.
  void _onTabs() {
    if (_tabs.access != null) appNavigator.ready(this);
  }

  void _onChange() {
    if (!mounted) return;
    // to the sign-in page, but not from under a sheet he is filling in: its
    // button tells him the same
    if (_center.sessionExpired && !appNavigator.hasPopup) {
      context.read<SessionController>().sessionExpired();
      return;
    }
    setState(() {});
  }

  void _open(List<InboxMessage> messages) {
    _center.dismiss();
    final message = messages.first;
    if (messages.length == 1 &&
        message.model != null &&
        message.resId != null) {
      // the page tells an error of the record itself
      _center.markRead(message).catchError((_) {});
      openNotification(
        message.model!,
        message.resId!,
        title: message.recordName ?? '',
      );
    } else if (appNavigator.topName != InboxScreen.routeName) {
      appNavigator.key.currentState?.push(InboxScreen.route());
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = appNavigator.hasPopup
        ? const <InboxMessage>[]
        : _center.arrived;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => SlideTransition(
              position: Tween(
                begin: const Offset(0, -1),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
            child: messages.isEmpty
                ? const SizedBox(width: double.infinity)
                : _Banner(
                    key: ValueKey((messages.first.key, messages.length)),
                    messages: messages,
                    onOpen: () => _open(messages),
                    onDismiss: _center.dismiss,
                  ),
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatefulWidget {
  const _Banner({
    super.key,
    required this.messages,
    required this.onOpen,
    required this.onDismiss,
  });

  final List<InboxMessage> messages;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  State<_Banner> createState() => _BannerState();
}

class _BannerState extends State<_Banner> {
  Timer? _leaves;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // with a screen reader it stays until the user closes it
    if (MediaQuery.accessibleNavigationOf(context)) {
      _leaves?.cancel();
    } else {
      _leaves ??= Timer(NotificationLayer.stays, widget.onDismiss);
    }
  }

  @override
  void dispose() {
    _leaves?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final single = messages.length == 1 ? messages.first : null;
    final title = single == null
        ? tr('{count} new notifications', {'count': messages.length})
        : noticeTitle(single);
    final body = single == null
        ? [for (final m in messages.take(3)) noticeTitle(m)].join('\n')
        : single.body;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: GestureDetector(
              // pushed up, like the phone's own banners
              onVerticalDragEnd: (drag) {
                if ((drag.primaryVelocity ?? 0) < 0) widget.onDismiss();
              },
              child: Semantics(
                container: true,
                liveRegion: true,
                // the keyboard stays with the field he is typing in
                child: ExcludeFocus(
                  child: Material(
                    color: AppColors.surface,
                    elevation: 8,
                    shadowColor: Colors.black54,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: AppColors.gold),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onOpen,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          14,
                          12,
                          4,
                          4,
                        ),
                        child: _content(single, title, body),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(InboxMessage? single, String title, String body) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: NoticeIcon(kind: single?.notice, many: single == null),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UserText(
              title,
              besideTheApps: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(15, weight: FontWeight.w600),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 3),
              UserText(
                body,
                besideTheApps: true,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppText.body(13.5, color: AppColors.muted, height: 1.35),
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: widget.onOpen,
                child: Text(
                  tr('Open'),
                  style: AppText.body(
                    14,
                    color: AppColors.goldDark,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      // no tooltip: the banner is above the pages, where tooltips live
      IconButton(
        icon: Icon(
          Icons.close_rounded,
          size: 20,
          color: AppColors.muted,
          semanticLabel: tr('Dismiss'),
        ),
        onPressed: widget.onDismiss,
      ),
    ],
  );
}
