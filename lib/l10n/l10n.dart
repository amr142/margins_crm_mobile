import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:shared_preferences/shared_preferences.dart';

import 'ar.dart';

enum AppLanguage { en, ar }

/// Current app language. English text is the key; [arabic] holds the translations.
class L10n extends ChangeNotifier {
  L10n._();

  static final L10n instance = L10n._();

  static AppLanguage language = AppLanguage.en;

  static bool get isArabic => language == AppLanguage.ar;

  static String get localeName => isArabic ? 'ar' : 'en';

  static Locale get locale => Locale(localeName);

  static TextDirection get direction =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  static const _key = 'app_language';

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      language = prefs.getString(_key) == 'ar'
          ? AppLanguage.ar
          : AppLanguage.en;
    } catch (_) {
      language = AppLanguage.en;
    }
  }

  Future<void> set(AppLanguage value) async {
    if (value == language) return;
    language = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value.name);
    } catch (_) {
      // the choice still applies until the app is closed
    }
  }
}

/// Translates an English UI text. `{name}` placeholders are replaced by [args].
String tr(String english, [Map<String, Object?> args = const {}]) {
  var text = L10n.isArabic ? (arabic[english] ?? english) : english;
  for (final entry in args.entries) {
    text = text.replaceAll('{${entry.key}}', '${entry.value ?? ''}');
  }
  return text;
}

/// Dates in the app language, with Latin digits (as used in Egyptian business documents).
DateFormat appDateFormat(String pattern) =>
    DateFormat(pattern, L10n.localeName)..useNativeDigits = false;

final _amount = NumberFormat.decimalPattern('en_US');

/// An amount with its currency (EGP when Odoo gives none), without decimals.
String formatAmount(num value, String? currency) =>
    '${currency ?? 'EGP'} ${_amount.format(value.round())}';

/// Talk time of a call: 222 -> "3:42", 3725 -> "1:02:05".
String formatCallTime(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = seconds ~/ 3600, minutes = seconds % 3600 ~/ 60;
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds % 60)}'
      : '$minutes:${two(seconds % 60)}';
}
