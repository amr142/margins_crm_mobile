import 'dart:async';

import 'package:flutter/material.dart';

import 'features/forms/open_record.dart';

/// Opens the record of a notification, from anywhere: the banner of the app,
/// and later a phone notification the user tapped. While the app starts or the
/// user signs in, the record waits and opens as soon as he is in.
void openNotification(String model, int id, {String title = ''}) =>
    appNavigator._openLater(model, id, title);

/// The app's navigator, for what happens outside a page (notifications, the
/// end of the session).
final appNavigator = AppNavigator._();

class AppNavigator extends NavigatorObserver with ChangeNotifier {
  AppNavigator._();

  final key = GlobalKey<NavigatorState>();
  final _routes = <Route<dynamic>>[];

  /// A sheet, a dialog or a menu is open: nothing may cover it.
  bool get hasPopup => _routes.lastOrNull is PopupRoute;

  /// The name given to the page on top, when it has one.
  String? get topName => _routes.lastOrNull?.settings.name;

  /// Back to the first page at once, without the pages leaving one by one:
  /// they cannot be drawn any more once the user is signed out.
  void closePages() {
    final navigator = key.currentState;
    if (navigator == null) return;
    for (final route in [..._routes.skip(1)].reversed) {
      navigator.removeRoute(route);
    }
  }

  // ---------------------------------------------------------------- opening

  (String, int, String)? _waiting;

  /// The signed-in part of the app, once it can open records.
  Object? _ready;

  void _openLater(String model, int id, String title) {
    _waiting = (model, id, title);
    _open();
  }

  /// [app] can open records: the user is signed in and his rights are known.
  void ready(Object app) {
    if (identical(_ready, app)) return;
    _ready = app;
    // not while the pages are being built
    scheduleMicrotask(_open);
  }

  void gone(Object app) {
    if (identical(_ready, app)) _ready = null;
  }

  void _open() {
    final context = key.currentContext;
    if (_ready == null || context == null) return;
    final record = _waiting;
    if (record == null) return;
    _waiting = null;
    final (model, id, title) = record;
    openRecord(context, model, id, title: title);
  }

  // --------------------------------------------------------------- watching

  bool _telling = false;

  void _changed() {
    if (_telling) return;
    _telling = true;
    // pages also change while others are being built
    scheduleMicrotask(() {
      _telling = false;
      notifyListeners();
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // the first page of a new navigator
    if (previousRoute == null) _routes.clear();
    _routes.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  void _remove(Route<dynamic> route) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) return;
    if (index < 0) {
      _routes.add(newRoute);
    } else {
      _routes[index] = newRoute;
    }
    _changed();
  }
}
