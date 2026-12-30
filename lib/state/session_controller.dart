import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_navigator.dart';
import '../core/odoo/odoo_client.dart';
import '../data/crm_backend.dart';
import '../data/demo_backend.dart';
import '../data/models.dart';
import '../data/odoo_backend.dart';
import 'recent_records.dart';

/// [unreachable]: the user is signed in, but the server did not answer when
/// the app started.
enum SessionStatus { starting, unreachable, signedOut, awaitingOtp, signedIn }

/// The server of the app. The user is not asked for it; another one, like the
/// test server, is chosen at build time: --dart-define=ODOO_URL=https://...
const defaultServerUrl = String.fromEnvironment(
  'ODOO_URL',
  defaultValue: 'https://erp.marginsdev.com',
);

/// Empty: the server picks its database (dbfilter), as on its website login page.
const defaultDatabase = String.fromEnvironment('ODOO_DB');

/// Keeps who is signed in. The Odoo session id is kept in the platform's
/// secure storage; the server it belongs to in preferences.
class SessionController extends ChangeNotifier {
  SessionController({
    FlutterSecureStorage? secureStorage,
    this.serverUrl = defaultServerUrl,
    this.database = defaultDatabase,
  }) : _secure = secureStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secure;

  SessionStatus status = SessionStatus.starting;
  CrmBackend? backend;
  final String serverUrl;
  final String database;
  OdooClient? _pendingClient;

  /// Why the server could not be reached at start ([SessionStatus.unreachable]).
  Object? startError;

  /// Odoo ended the session: told on the sign-in page.
  bool expired = false;

  static const _kServer = 'server_url';
  static const _kSession = 'odoo_session_id';

  /// Signs in again with the session kept on the phone. Only Odoo saying that
  /// it expired ends it: without a connection it stays for the next try.
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_kServer) case final String kept
        when kept != serverUrl) {
      await _leaveServer(prefs);
    }
    String? sessionId;
    try {
      sessionId = await _secure.read(key: _kSession);
    } catch (_) {
      sessionId = null;
    }
    if (sessionId != null) {
      try {
        final client = _newClient(sessionId);
        await _finishSignIn(client);
        return;
      } catch (error) {
        if (error is! OdooException || !error.isSessionExpired) {
          startError = error;
          status = SessionStatus.unreachable;
          notifyListeners();
          return;
        }
        await _forgetSession();
        expired = true;
      }
    }
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  /// Tries the kept session again, when the server did not answer at start.
  Future<void> retry() async {
    if (status != SessionStatus.unreachable) return;
    status = SessionStatus.starting;
    notifyListeners();
    await restore();
  }

  /// To the sign-in page, instead of waiting for the server.
  void signInAgain() {
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  OdooClient _newClient([String? sessionId]) {
    final client = OdooClient(baseUrl: serverUrl, sessionId: sessionId);
    client.onSessionChanged = _saveSession;
    return client;
  }

  Future<void> _saveSession(String value) async {
    try {
      await _secure.write(key: _kSession, value: value);
    } catch (_) {
      // signed in until the app is closed
    }
  }

  Future<void> _saveServer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kServer, serverUrl);
  }

  /// The app was made for another server before this version: its session is
  /// not sent to this one, and its records are not the ones of this one.
  Future<void> _leaveServer(SharedPreferences prefs) async {
    await _forgetSession();
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(RecentRecords.keyPrefix)) await prefs.remove(key);
    }
    await prefs.setString(_kServer, serverUrl);
  }

  Future<void> _forgetSession() async {
    try {
      await _secure.delete(key: _kSession);
    } catch (_) {}
  }

  Future<void> signIn({required String login, required String password}) async {
    await _saveServer();
    final client = _newClient();
    final needsOtp = await client.authenticate(
      db: database,
      login: login.trim(),
      password: password,
    );
    if (needsOtp) {
      _pendingClient = client;
      status = SessionStatus.awaitingOtp;
      notifyListeners();
      return;
    }
    await _finishSignIn(client);
  }

  Future<void> verifyOtp(String code) async {
    final client = _pendingClient;
    if (client == null) {
      status = SessionStatus.signedOut;
      notifyListeners();
      return;
    }
    await client.verifyOtp(code.trim());
    await _finishSignIn(client);
  }

  void cancelOtp() {
    _pendingClient = null;
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  Future<void> _finishSignIn(OdooClient client) async {
    final info = await client.sessionInfo();
    final sessionId = client.sessionId;
    if (sessionId != null) await _saveSession(sessionId);
    final user = AppUser(
      id: (info['uid'] as num).toInt(),
      name: '${info['name'] ?? info['username'] ?? ''}',
      login: '${info['username'] ?? ''}',
      companyName: _companyName(info),
    );
    _pendingClient = null;
    expired = false;
    backend = OdooBackend(client, user);
    status = SessionStatus.signedIn;
    notifyListeners();
  }

  String? _companyName(Map<String, dynamic> info) {
    final companies = info['user_companies'];
    if (companies is Map) {
      final current = companies['current_company'];
      final allowed = companies['allowed_companies'];
      if (allowed is Map) {
        final company = allowed['$current'];
        if (company is Map) return '${company['name']}';
      }
    }
    return null;
  }

  void startDemo() {
    expired = false;
    backend = DemoBackend();
    status = SessionStatus.signedIn;
    notifyListeners();
  }

  Future<void> signOut() async {
    await backend?.logout();
    await _forgetSession();
    expired = false;
    backend = null;
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  /// Called by screens when Odoo answers that the session expired.
  Future<void> sessionExpired() async {
    // several calls may find out at the same time
    final ended = backend;
    if (ended == null || ended.isDemo) return;
    // the sign-in page is under them
    appNavigator.closePages();
    await _forgetSession();
    if (backend != ended) return;
    expired = true;
    backend = null;
    status = SessionStatus.signedOut;
    notifyListeners();
  }
}
