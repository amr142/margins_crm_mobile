import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The menus (models) the user starred, shown first on the Apps tab; one
/// list per user of a server, on the phone. Storage errors are ignored.
class FavoriteMenus extends ChangeNotifier {
  FavoriteMenus._(this.scope);

  static final _byScope = <String, FavoriteMenus>{};

  /// The favorites of [scope] (see recentScope), loaded once.
  static FavoriteMenus of(String scope) =>
      _byScope.putIfAbsent(scope, () => FavoriteMenus._(scope).._load());

  /// Forgets the loaded lists (tests, sign out).
  @visibleForTesting
  static void reset() => _byScope.clear();

  final String scope;
  final List<String> _models = [];
  bool loaded = false;

  String get _key => 'favorite_menus/$scope';

  /// The starred models, in the order they were starred.
  List<String> get models => List.unmodifiable(_models);

  bool contains(String model) => _models.contains(model);

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _models
        ..clear()
        ..addAll(prefs.getStringList(_key) ?? const []);
    } catch (_) {
      // nothing starred
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> toggle(String model) async {
    if (!_models.remove(model)) _models.add(model);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _models);
    } catch (_) {
      // kept for this run of the app
    }
  }
}
