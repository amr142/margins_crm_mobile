import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/odoo/odoo_client.dart';
import '../data/crm_backend.dart';
import '../data/models.dart';

/// The notifications of the signed-in user while the app is open: the unread
/// count of the bell, and the ones that just arrived, for the banner.
///
/// Looks at the server when the app starts, when the user is back in it, and
/// every minute in between; never while the app is in the background, never
/// twice at a time. Without a connection it says nothing and tries again.
class NotificationCenter extends ChangeNotifier with WidgetsBindingObserver {
  NotificationCenter(this.backend, {this.every = const Duration(minutes: 1)});

  final CrmBackend backend;
  final Duration every;

  int unread = 0;

  /// Arrived while the app runs, not opened or dismissed yet; newest first.
  List<InboxMessage> arrived = const [];

  /// Goes up each time something new arrives: the Inbox page reloads.
  int arrivals = 0;

  /// Odoo ended the session. Nothing is asked any more.
  bool sessionExpired = false;

  Timer? _timer;
  bool _disposed = false;
  Future<void>? _checking;

  /// The unread notifications seen so far, and the date of the newest one;
  /// null until the first answer: what is there at the start is not new.
  Set<Object>? _seen;
  DateTime? _newest;

  /// Odoo may save a notification a moment after a newer one.
  static const _late = Duration(minutes: 1);

  /// Goes up when a "mark as read" starts and ends: the count of a check
  /// that ran meanwhile is out of date.
  int _changes = 0;
  int _lastMark = 0;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      return;
    }
    _watch();
    await check();
  }

  void _watch() {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => check());
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _rest();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _rest();
    } else if (state == AppLifecycleState.resumed &&
        _timer == null &&
        !sessionExpired) {
      _watch();
      check();
    }
  }

  // --------------------------------------------------------------- arriving

  /// Looks now; with a look already running, waits for that one.
  Future<void> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<void> _check() async {
    if (sessionExpired) return;
    final changes = _changes;
    final InboxNews news;
    try {
      news = await backend.inboxNews();
    } on OdooException catch (error) {
      if (error.isSessionExpired && !_disposed) {
        sessionExpired = true;
        _rest();
        notifyListeners();
      }
      return;
    } catch (_) {
      return; // the badge is a hint; the Inbox page shows errors
    }
    if (_disposed) return;
    final added = _take(news.newest);
    // something was read meanwhile: this count is old, that one's answer tells
    final count = changes == _changes ? news.unread : unread;
    if (added.isEmpty && count == unread) return;
    unread = count;
    if (added.isNotEmpty) {
      arrived = [...added, ...arrived];
      arrivals++;
    }
    notifyListeners();
  }

  /// The messages of [newest] that were not there the last time.
  List<InboxMessage> _take(List<InboxMessage> newest) {
    final seen = _seen;
    final since = _newest?.subtract(_late);
    final added = [
      if (seen != null)
        for (final message in newest)
          // an older one only moved up: newer ones were read elsewhere
          if (!seen.contains(message.key) &&
              (since == null || !message.date.isBefore(since)))
            message,
    ];
    _seen = {...?seen, for (final message in newest) message.key};
    for (final message in newest) {
      final last = _newest;
      if (last == null || message.date.isAfter(last)) _newest = message.date;
    }
    return added;
  }

  /// The banner was opened or closed.
  void dismiss() {
    if (arrived.isEmpty) return;
    arrived = const [];
    notifyListeners();
  }

  // ---------------------------------------------------------------- reading

  Future<void> markRead(InboxMessage message) async {
    _forget((m) => m.key == message.key);
    await _mark(() => backend.markRead([message]));
  }

  Future<void> markAllRead() async {
    _forget((_) => true);
    await _mark(() async {
      await backend.markAllRead();
      return 0;
    });
  }

  /// The record is on the screen: its notifications are read, from wherever
  /// it was opened. Nobody waits for it, nobody hears when it fails.
  Future<void> recordOpened(String model, int id) async {
    // nothing to read, unless the first answer is still on its way
    if (_disposed || (unread == 0 && _seen != null)) return;
    _forget((m) => m.model == model && m.resId == id);
    try {
      await _mark(
        () async => await backend.markRecordRead(model, id) ?? unread,
      );
    } catch (_) {
      // the Inbox still shows them unread
    }
  }

  Future<void> _mark(Future<int?> Function() action) async {
    final mark = ++_lastMark;
    _changes++;
    final int? count;
    try {
      count = await action();
    } finally {
      _changes++;
    }
    if (_disposed) return;
    if (count == null) {
      await check();
    } else if (mark == _lastMark && count != unread) {
      unread = count;
      notifyListeners();
    }
  }

  void _forget(bool Function(InboxMessage message) which) {
    final left = [
      for (final message in arrived)
        if (!which(message)) message,
    ];
    if (left.length == arrived.length) return;
    arrived = left;
    notifyListeners();
  }
}
