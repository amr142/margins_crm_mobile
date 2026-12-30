import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A call found in the phone's own call log.
class DialedCall {
  const DialedCall({required this.start, required this.seconds});

  final DateTime start;

  /// Talk time: 0 when nobody answered.
  final int seconds;
}

/// The phone's call log (Android, MainActivity.kt). iPhones give no app access
/// to it: [supported] is false and the user confirms the duration himself.
class PhoneCallLog {
  const PhoneCallLog();

  static const _channel = MethodChannel('margins_crm/call_log');

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> _ask(String method) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The user allowed the app to read the call log.
  Future<bool> granted() => _ask('granted');

  /// Asks for it (Android's own dialog); true when allowed.
  Future<bool> request() => _ask('request');

  /// A call is ringing or running now.
  Future<bool> inCall() => _ask('inCall');

  /// The page of the app in the phone's settings, to allow it later.
  Future<void> openSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openSettings');
    } on PlatformException {
      // nothing to open
    }
  }

  /// The calls made to [number] between [from] and [to], oldest first.
  Future<List<DialedCall>> outgoing(
    String number, {
    required DateTime from,
    required DateTime to,
  }) async {
    if (!supported) return const [];
    try {
      final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'outgoing',
        {
          'number': number,
          'from': from.millisecondsSinceEpoch,
          'to': to.millisecondsSinceEpoch,
        },
      );
      return [
        for (final row in rows ?? const <Map<Object?, Object?>>[])
          DialedCall(
            start: DateTime.fromMillisecondsSinceEpoch(row['date'] as int),
            seconds: row['duration'] as int,
          ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}

/// The numbers written in a phone field, ready to dial: Arabic digits as
/// Latin ones, no spaces or dashes; "0100… / 0111…" gives two numbers.
List<String> dialableNumbers(String? text) {
  if (text == null) return const [];
  final latin = String.fromCharCodes([
    for (final c in text.runes)
      if (c >= 0x660 && c <= 0x669)
        c - 0x660 + 0x30
      else if (c >= 0x6F0 && c <= 0x6F9)
        c - 0x6F0 + 0x30
      else
        c,
  ]);
  return [
    for (final part in latin.split(RegExp(r'[/\\,;|\n،؛]')))
      if (part.replaceAll(RegExp(r'\D'), '').length >= 3)
        '${part.trim().startsWith('+') ? '+' : ''}'
            '${part.replaceAll(RegExp(r'\D'), '')}',
  ];
}
