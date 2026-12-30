import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/odoo/odoo_client.dart';
import '../core/phone/phone_call_log.dart';
import '../data/crm_backend.dart';
import '../data/models.dart';

/// A call the app opened the dialer for, not logged yet.
class PendingCall {
  const PendingCall({
    required this.model,
    required this.recordId,
    required this.number,
    required this.dialedAt,
    required this.until,
  });

  final String model;
  final int recordId;
  final String number;
  final DateTime dialedAt;

  /// Calls to the number after this time are not this one: the number was
  /// dialed again (maybe from another record), or too late.
  final DateTime until;

  PendingCall endingAt(DateTime time) => PendingCall(
    model: model,
    recordId: recordId,
    number: number,
    dialedAt: dialedAt,
    until: time.isBefore(until) ? time : until,
  );

  bool isSame(PendingCall other) =>
      model == other.model &&
      recordId == other.recordId &&
      dialedAt == other.dialedAt;

  Map<String, dynamic> toJson() => {
    'model': model,
    'id': recordId,
    'number': number,
    'dialed_at': dialedAt.millisecondsSinceEpoch,
    'until': until.millisecondsSinceEpoch,
  };

  static PendingCall? fromJson(Object? json) {
    if (json is! Map) return null;
    final model = json['model'], id = json['id'], number = json['number'];
    final at = json['dialed_at'], until = json['until'];
    if (model is! String ||
        id is! int ||
        number is! String ||
        at is! int ||
        until is! int) {
      return null;
    }
    return PendingCall(
      model: model,
      recordId: id,
      number: number,
      dialedAt: DateTime.fromMillisecondsSinceEpoch(at),
      until: DateTime.fromMillisecondsSinceEpoch(until),
    );
  }
}

/// Logs in Odoo the calls made from a ticket or a lead, with their time and
/// duration.
///
/// The call is written on the phone before the dialer opens, then read from
/// the phone's call log when the user is back, then sent: closing the app
/// during the call or losing the connection does not lose it. When the call
/// log cannot be read (iPhone, permission refused) the page asks the user
/// ([toConfirm]).
class CustomerCallLogger extends ChangeNotifier with WidgetsBindingObserver {
  CustomerCallLogger(
    this.backend, {
    this.phone = const PhoneCallLog(),
    this.poll = const Duration(seconds: 1),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CrmBackend backend;
  final PhoneCallLog phone;

  /// Pause between two looks at the phone.
  final Duration poll;
  final DateTime Function() _now;

  /// The calls made within this time after the dialer was opened belong to
  /// the record (the user may dial again, or call a little later).
  static const window = Duration(hours: 1);

  /// The phone's clock may note the call just before the app does.
  static const _margin = Duration(seconds: 5);

  /// How many times the call log is read for a call that just ended: Android
  /// writes it a moment after.
  static const _reads = 6;

  /// The dialer was opened for them; oldest first.
  List<PendingCall> pending = const [];

  /// Calls waiting to be sent to Odoo.
  List<LoggedCall> outbox = const [];

  /// The calls whose duration the user must confirm; oldest first.
  List<PendingCall> toConfirm = const [];

  PendingCall? nextToConfirm(String model, int id) => toConfirm
      .where((call) => call.model == model && call.recordId == id)
      .firstOrNull;

  /// The question about a call, while it is on the screen.
  Future<void>? asking;

  /// Not logged yet, and not given up by the user.
  bool isPending(PendingCall call) => pending.any(call.isSame);

  /// What became of [call] once logged (the last one, when dialed again).
  LoggedCall? resultOf(PendingCall call) => [...lastSaved, ...outbox]
      .where(
        (logged) =>
            logged.model == call.model &&
            logged.recordId == call.recordId &&
            logged.number == call.number &&
            !logged.start.isBefore(call.dialedAt.subtract(_margin)),
      )
      .lastOrNull;

  /// How long the user was away from the app for a call, when known.
  Duration? awayFor(PendingCall call) => _away[call.dialedAt];
  final _away = <DateTime, Duration>{};

  /// The last calls saved in Odoo, and how many times calls were saved.
  List<LoggedCall> lastSaved = const [];
  int savedCount = 0;

  /// Odoo's refusal of the last call, shown once.
  String? lastError;

  bool _foreground = true;
  bool _disposed = false;
  bool _checking = false;
  bool _checkAgain = false;
  Future<void> _looked = Future.value();
  bool _sending = false;
  DateTime? _leftAt;

  /// One list per user of a server: a call is logged by who made it.
  String get _key =>
      'ticket_calls/${backend.webUrl ?? 'demo'}#${backend.user.id}';

  /// Reads what an earlier run of the app left, and starts watching.
  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final (savedPending, savedOutbox) = await _load();
    if (_disposed) return;
    // calls started while loading stay
    pending = [...savedPending, ...pending];
    outbox = [...savedOutbox, ...outbox];
    if (outbox.isNotEmpty) notifyListeners();
    await check();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_foreground) _leftAt = _now();
      _foreground = false;
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      final left = _leftAt;
      _leftAt = null;
      if (left != null) check(away: _now().difference(left));
    }
  }

  // ---------------------------------------------------------------- calling

  static const _askedKey = 'ticket_calls/permission_asked';

  /// The phone can give the duration but the user was never asked to allow it.
  Future<bool> shouldAskPermission() async {
    if (!phone.supported || await phone.granted()) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_askedKey) ?? false) return false;
      await prefs.setBool(_askedKey, true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Remembers the call, before the dialer opens.
  Future<PendingCall> dialing(String model, int recordId, String number) async {
    final now = _now();
    final call = PendingCall(
      model: model,
      recordId: recordId,
      number: number,
      dialedAt: now,
      until: now.add(window),
    );
    pending = [
      for (final other in pending)
        if (other.number == number)
          other.endingAt(now.subtract(_margin))
        else
          other,
      call,
    ];
    await _save();
    return call;
  }

  /// The dialer did not open.
  Future<void> cancelled(PendingCall call) => _forget(call);

  /// The phone was read for the pending calls (at once when it is not being
  /// read now); the sending may still run.
  Future<void> get looked => _looked;

  /// Looks for the pending calls, then sends the calls waiting.
  Future<void> check({Duration? away}) async {
    if (_checking) {
      _checkAgain = true;
      return;
    }
    _checking = true;
    final looked = Completer<void>();
    _looked = looked.future;
    try {
      do {
        _checkAgain = false;
        await _findPending(away);
      } while (_checkAgain && !_disposed && _foreground);
    } finally {
      _checking = false;
      looked.complete();
    }
    await send();
  }

  Future<void> _findPending(Duration? away) async {
    if (pending.isEmpty || _disposed) return;
    if (!await phone.granted()) {
      // the user confirms them one by one; old ones are forgotten
      final now = _now();
      pending = [
        for (final call in pending)
          if (now.difference(call.dialedAt) < const Duration(days: 1)) call,
      ];
      await _save();
      // the time away is the one of the last call; its first value counts
      // (not a later visit to the phone's settings)
      if (away != null && pending.isNotEmpty) {
        _away.putIfAbsent(pending.last.dialedAt, () => away);
      }
      toConfirm = pending;
      _notify();
      return;
    }
    toConfirm = const [];
    // back in the app during the call (speaker): wait for its end
    while (await phone.inCall()) {
      await Future<void>.delayed(poll * 2);
      if (_disposed || !_foreground) return;
    }
    for (final call in [...pending]) {
      var found = const <DialedCall>[];
      for (var i = 0; i < _reads; i++) {
        found = await phone.outgoing(
          call.number,
          from: call.dialedAt.subtract(_margin),
          to: call.until,
        );
        if (_disposed) return;
        // over: nothing more will come
        if (found.isNotEmpty || _now().isAfter(call.until)) break;
        await Future<void>.delayed(poll);
        if (_disposed || !_foreground) return;
      }
      if (found.isEmpty) {
        // not called yet: looked for again until its time is over
        if (_now().isAfter(call.until)) await _forget(call);
        continue;
      }
      await _queue([
        for (final dialed in found)
          LoggedCall(
            model: call.model,
            recordId: call.recordId,
            number: call.number,
            start: dialed.start,
            seconds: dialed.seconds,
            answered: dialed.seconds > 0,
            reference: 'a-${dialed.start.millisecondsSinceEpoch}',
          ),
      ], done: call);
    }
  }

  /// The user's answer for a call of [toConfirm]; [answered] null: he did not
  /// call.
  Future<void> confirm(
    PendingCall call, {
    bool? answered,
    int seconds = 0,
  }) async {
    // answered: off the list before anything redraws, or it is asked again
    _away.remove(call.dialedAt);
    toConfirm = [
      for (final other in toConfirm)
        if (!other.isSame(call)) other,
    ];
    if (answered == null) {
      await _forget(call);
    } else {
      await _queue([
        LoggedCall(
          model: call.model,
          recordId: call.recordId,
          number: call.number,
          start: call.dialedAt,
          seconds: answered ? seconds : 0,
          answered: answered,
          manual: true,
          reference: 'm-${call.dialedAt.millisecondsSinceEpoch}',
        ),
      ], done: call);
    }
    _notify();
    await send();
  }

  // ---------------------------------------------------------------- sending

  /// Sends the waiting calls; what cannot be sent stays for the next time.
  Future<void> send() async {
    if (_sending || outbox.isEmpty) return;
    _sending = true;
    try {
      while (outbox.isNotEmpty && !_disposed) {
        final first = outbox.first;
        final batch = [
          for (final call in outbox)
            if (call.model == first.model && call.recordId == first.recordId)
              call,
        ];
        try {
          await backend.logCalls(first.model, first.recordId, batch);
          lastSaved = batch;
          savedCount++;
        } on OdooException catch (error) {
          final refused =
              error.type == OdooErrorType.validation ||
              error.type == OdooErrorType.accessDenied;
          // no connection, signed out, server down: later
          if (!refused) return;
          lastError = error.message;
        }
        outbox = [
          for (final call in outbox)
            if (!batch.contains(call)) call,
        ];
        await _save();
        _notify();
      }
    } catch (_) {
      // kept on the phone, sent the next time
    } finally {
      _sending = false;
    }
  }

  /// Shown once.
  String? takeError() {
    final error = lastError;
    lastError = null;
    return error;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------- on the phone

  Future<void> _forget(PendingCall call) async {
    pending = [
      for (final other in pending)
        if (!other.isSame(call)) other,
    ];
    await _save();
  }

  Future<void> _queue(List<LoggedCall> calls, {required PendingCall done}) {
    outbox = [
      ...outbox,
      for (final call in calls)
        if (!outbox.any(
          (c) =>
              c.model == call.model &&
              c.recordId == call.recordId &&
              c.reference == call.reference,
        ))
          call,
    ];
    _notify();
    // saved together: a call is never in neither list
    return _forget(done);
  }

  Future<(List<PendingCall>, List<LoggedCall>)> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return (const <PendingCall>[], const <LoggedCall>[]);
      final json = jsonDecode(raw) as Map;
      return (
        [
          for (final item in json['pending'] as List)
            ?PendingCall.fromJson(item),
        ],
        [for (final item in json['outbox'] as List) ?LoggedCall.fromJson(item)],
      );
    } catch (_) {
      return (const <PendingCall>[], const <LoggedCall>[]);
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'pending': [for (final call in pending) call.toJson()],
          'outbox': [for (final call in outbox) call.toJson()],
        }),
      );
    } catch (_) {
      // still in memory: calling must work even when the phone cannot save
    }
  }
}
