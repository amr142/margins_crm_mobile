import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A record the user opened lately (shown on the Apps tab to get back to it).
class RecentRecord {
  const RecentRecord({
    required this.model,
    required this.id,
    required this.title,
    this.status,
    this.description,
  });

  final String model;
  final int id;
  final String title;
  final String? status;
  final String? description;

  Map<String, dynamic> toJson() => {
    'model': model,
    'id': id,
    'title': title,
    'status': status,
    'description': description,
  };

  static RecentRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final model = json['model'];
    final id = json['id'];
    if (model is! String || id is! int) return null;
    return RecentRecord(
      model: model,
      id: id,
      title: '${json['title'] ?? ''}',
      status: json['status'] as String?,
      description: json['description'] as String?,
    );
  }
}

/// The last records the user opened, per server and user, on the phone.
/// Storage errors are ignored: the list is a convenience.
class RecentRecords {
  RecentRecords._();

  static const max = 8;

  static const keyPrefix = 'recent_records/';

  static String _key(String scope) => '$keyPrefix$scope';

  static Future<List<RecentRecord>> load(String scope) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(scope));
      if (raw == null) return const [];
      return [
        for (final item in jsonDecode(raw) as List)
          ?RecentRecord.fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> add(String scope, RecentRecord record) async {
    try {
      final list = [
        record,
        for (final r in await load(scope))
          if (r.model != record.model || r.id != record.id) r,
      ].take(max).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(scope),
        jsonEncode([for (final r in list) r.toJson()]),
      );
    } catch (_) {
      // not saved: the list stays as it was
    }
  }

  static Future<void> clear(String scope) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(scope));
    } catch (_) {}
  }
}

/// The scope of the recent list: one per user of a server.
String recentScope(int uid, String login) => '$login#$uid';
