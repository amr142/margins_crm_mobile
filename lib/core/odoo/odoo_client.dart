import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../l10n/l10n.dart';

/// Error returned by Odoo (or the network) in a form the screens can show.
class OdooException implements Exception {
  OdooException(this.message, {this.type = OdooErrorType.server, this.details});

  final String message;
  final OdooErrorType type;
  final String? details;

  bool get isSessionExpired => type == OdooErrorType.sessionExpired;

  @override
  String toString() => message;
}

enum OdooErrorType {
  network,
  notFound,
  sessionExpired,
  accessDenied,
  validation,
  server,
}

/// Minimal Odoo JSON-RPC client: session cookie login, ORM calls through
/// /web/dataset/call_kw. Every call runs as the signed-in user, so Odoo's
/// access rights and record rules apply exactly as in the web client.
class OdooClient {
  OdooClient({required String baseUrl, this.sessionId, http.Client? httpClient})
    : baseUrl = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'),
      _http = httpClient ?? http.Client();

  final Uri baseUrl;
  final http.Client _http;
  String? sessionId;
  Map<String, dynamic> userContext = {};
  int _requestId = 0;

  /// Called whenever Odoo rotates the session cookie.
  void Function(String sessionId)? onSessionChanged;

  final Map<String, Map<String, dynamic>> _fieldsCache = {};

  /// A file of the signed-in session (report PDF), its bytes.
  Future<List<int>> download(String path) async =>
      (await downloadFile(path)).bytes;

  /// A file of the signed-in session with its type and name
  /// (`/web/content/<attachment>`, reports).
  Future<OdooFile> downloadFile(String path) async {
    final uri = baseUrl.resolve(
      path.startsWith('/') ? path.substring(1) : path,
    );
    final http.Response response;
    try {
      response = await _http
          .get(
            uri,
            headers: {if (sessionId != null) 'Cookie': 'session_id=$sessionId'},
          )
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      throw OdooException(
        tr('Cannot reach the server. Check the internet connection.'),
        type: OdooErrorType.network,
      );
    }
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || type.contains('text/html')) {
      // the server's own failure (a file missing on the server, a report
      // that cannot be made): the website fails the same way
      throw OdooException(
        tr(
          'Odoo could not send this file (error {code}). It may be missing on the server.',
          {'code': response.statusCode},
        ),
      );
    }
    final disposition = response.headers['content-disposition'] ?? '';
    final name = RegExp(r"""filename\*=UTF-8''([^;]+)|filename="?([^";]+)""")
        .firstMatch(disposition);
    return OdooFile(
      bytes: response.bodyBytes,
      contentType: type.split(';').first.trim(),
      name: name == null
          ? null
          : Uri.decodeComponent(name.group(1) ?? name.group(2) ?? ''),
    );
  }

  Future<dynamic> jsonRpc(String path, Map<String, dynamic> params) async {
    final uri = baseUrl.resolve(
      path.startsWith('/') ? path.substring(1) : path,
    );
    http.Response response;
    try {
      response = await _http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              if (sessionId != null) 'Cookie': 'session_id=$sessionId',
            },
            body: jsonEncode({
              'jsonrpc': '2.0',
              'method': 'call',
              'params': params,
              'id': ++_requestId,
            }),
          )
          .timeout(const Duration(seconds: 40));
    } catch (error) {
      throw OdooException(
        tr('Cannot reach the server. Check the internet connection.'),
        type: OdooErrorType.network,
        details: '$error',
      );
    }
    _captureSession(response.headers['set-cookie']);
    if (response.statusCode == 404) {
      throw OdooException('Not found: $path', type: OdooErrorType.notFound);
    }
    if (response.statusCode >= 400) {
      throw OdooException(
        'Server error ${response.statusCode}',
        type: OdooErrorType.server,
      );
    }
    final Map<String, dynamic> body;
    try {
      body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw OdooException(
        tr('The server did not answer correctly. Try again later.'),
        type: OdooErrorType.server,
      );
    }
    final error = body['error'];
    if (error is Map) {
      throw _toException(error);
    }
    return body['result'];
  }

  OdooException _toException(Map error) {
    final data = (error['data'] as Map?) ?? const {};
    final name = '${data['name'] ?? ''}';
    final message = '${data['message'] ?? error['message'] ?? 'Odoo error'}';
    if (name.contains('SessionExpired') || (error['code'] == 100)) {
      return OdooException(
        tr('Your session has expired. Please sign in again.'),
        type: OdooErrorType.sessionExpired,
      );
    }
    if (name.contains('AccessError') || name.contains('AccessDenied')) {
      return OdooException(
        message,
        type: OdooErrorType.accessDenied,
        details: name,
      );
    }
    if (name.contains('ValidationError') || name.contains('UserError')) {
      return OdooException(
        message,
        type: OdooErrorType.validation,
        details: name,
      );
    }
    if (name.contains('NotFound') || message.contains('404')) {
      return OdooException(
        message,
        type: OdooErrorType.notFound,
        details: name,
      );
    }
    return OdooException(
      message,
      type: OdooErrorType.server,
      details: '${data['debug'] ?? name}',
    );
  }

  void _captureSession(String? setCookie) {
    if (setCookie == null) return;
    final match = RegExp(r'session_id=([^;,\s]+)').firstMatch(setCookie);
    if (match == null) return;
    final value = match.group(1)!;
    if (value != sessionId) {
      sessionId = value;
      onSessionChanged?.call(value);
    }
  }

  // ------------------------------------------------------------------ auth

  /// How the pending WhatsApp code must be verified (JSON API or the web form).
  bool _otpViaForm = false;

  /// A login route that exists but crashes (e.g. a module still calling the
  /// Odoo 17 `session.authenticate(db, login, password)`): try the next route.
  static bool _routeBroken(OdooException error) =>
      error.type == OdooErrorType.notFound ||
      error.type == OdooErrorType.server;

  /// Signs in and returns true when a WhatsApp code is still required.
  /// Tries, in order: the WhatsApp OTP JSON API (login_otp_whatsapp), Odoo's
  /// JSON session login, then the web login form (the same page as the website,
  /// which also runs the WhatsApp step of login_otp_whatsapp).
  Future<bool> authenticate({
    required String db,
    required String login,
    required String password,
  }) async {
    try {
      final result = await jsonRpc('/api/otp_login', {
        if (db.isNotEmpty) 'db': db,
        'login': login,
        'password': password,
      });
      if (result is Map && result['success'] == true) {
        _otpViaForm = false;
        return result['otp_required'] == true;
      }
      if (result is Map) {
        throw OdooException(
          '${result['message'] ?? tr('Wrong login or password')}',
          type: OdooErrorType.accessDenied,
        );
      }
    } on OdooException catch (error) {
      if (!_routeBroken(error)) rethrow;
    }
    if (db.isNotEmpty) {
      try {
        final result = await jsonRpc('/web/session/authenticate', {
          'db': db,
          'login': login,
          'password': password,
        });
        if (result is Map && result['uid'] != null && result['uid'] != false) {
          return false;
        }
        throw OdooException(
          tr('Wrong login or password'),
          type: OdooErrorType.accessDenied,
        );
      } on OdooException catch (error) {
        if (!_routeBroken(error)) rethrow;
      }
    }
    return _formLogin(db: db, login: login, password: password);
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? form,
  }) async {
    final request =
        http.Request(
            method,
            baseUrl.resolve(path.startsWith('/') ? path.substring(1) : path),
          )
          ..followRedirects = false
          ..headers.addAll({
            if (sessionId != null) 'Cookie': 'session_id=$sessionId',
          });
    if (form != null) request.bodyFields = form;
    try {
      final response = await http.Response.fromStream(
        await _http.send(request).timeout(const Duration(seconds: 40)),
      );
      _captureSession(response.headers['set-cookie']);
      return response;
    } catch (error) {
      throw OdooException(
        tr('Cannot reach the server. Check the internet connection.'),
        type: OdooErrorType.network,
        details: '$error',
      );
    }
  }

  Future<bool> _formLogin({
    required String db,
    required String login,
    required String password,
  }) async {
    final page = await _send(
      'GET',
      db.isEmpty
          ? '/web/login'
          : '/web/login?db=${Uri.encodeQueryComponent(db)}',
    );
    final csrf = RegExp(r'name="csrf_token"\s+value="([^"]+)"')
        .firstMatch(page.body)
        ?.group(1);
    if (csrf == null) {
      throw OdooException(
        tr('The server did not show its sign-in page. Try again later.'),
      );
    }
    final response = await _send(
      'POST',
      '/web/login',
      form: {
        'csrf_token': csrf,
        'login': login,
        'password': password,
        'redirect': '/odoo',
      },
    );
    final location = response.headers['location'] ?? '';
    if (response.statusCode >= 300 && response.statusCode < 400) {
      if (location.contains('/web/otp')) {
        _otpViaForm = true;
        return true;
      }
      return false;
    }
    final message = RegExp(r'alert-danger[^>]*>\s*([^<]+)')
        .firstMatch(response.body)
        ?.group(1)
        ?.trim();
    throw OdooException(
      message == null || message.isEmpty
          ? tr('Wrong login or password')
          : message,
      type: OdooErrorType.accessDenied,
    );
  }

  Future<void> verifyOtp(String code) async {
    if (_otpViaForm) {
      final response = await _send('POST', '/web/otp', form: {'otp': code});
      final location = response.headers['location'] ?? '';
      if (response.statusCode < 300 ||
          response.statusCode >= 400 ||
          location.contains('error') ||
          location.contains('/web/login')) {
        throw OdooException(
          tr('Invalid or expired code'),
          type: OdooErrorType.validation,
        );
      }
      return;
    }
    final result = await jsonRpc('/api/otp_verify', {'otp': code});
    if (result is! Map || result['success'] != true) {
      throw OdooException(
        '${(result is Map ? result['message'] : null) ?? 'Invalid or expired code'}',
        type: OdooErrorType.validation,
      );
    }
  }

  /// Current session (uid, name, user_context). Throws sessionExpired when signed out.
  Future<Map<String, dynamic>> sessionInfo() async {
    final result = await jsonRpc('/web/session/get_session_info', {});
    if (result is! Map || result['uid'] == null || result['uid'] == false) {
      throw OdooException('Not signed in', type: OdooErrorType.sessionExpired);
    }
    final info = Map<String, dynamic>.from(result);
    userContext = Map<String, dynamic>.from(
      (info['user_context'] as Map?) ?? const {},
    );
    return info;
  }

  /// A window action by xml id (what the web client loads when a button opens a wizard).
  Future<Map<String, dynamic>> loadAction(String xmlId) async {
    final result = await jsonRpc('/web/action/load', {
      'action_id': int.tryParse(xmlId) ?? xmlId,
    });
    if (result is! Map) {
      throw OdooException(
        'Action not found: $xmlId',
        type: OdooErrorType.notFound,
      );
    }
    return Map<String, dynamic>.from(result);
  }

  Future<void> logout() async {
    try {
      await jsonRpc('/web/session/destroy', {});
    } catch (_) {
      // signing out locally is enough when the server is unreachable
    }
    sessionId = null;
  }

  // ------------------------------------------------------------------ ORM

  Future<dynamic> callKw(
    String model,
    String method, {
    List<dynamic> args = const [],
    Map<String, dynamic> kwargs = const {},
    Map<String, dynamic>? context,
  }) {
    return jsonRpc('/web/dataset/call_kw/$model/$method', {
      'model': model,
      'method': method,
      'args': args,
      'kwargs': {
        ...kwargs,
        'context': {...userContext, ...?context},
      },
    });
  }

  Future<List<Map<String, dynamic>>> searchRead(
    String model, {
    List<dynamic> domain = const [],
    List<String> fields = const [],
    int? limit,
    int offset = 0,
    String? order,
    Map<String, dynamic>? context,
  }) async {
    final available = await existingFields(model, fields);
    final result = await callKw(
      model,
      'search_read',
      kwargs: {
        'domain': domain,
        'fields': available,
        'offset': offset,
        'limit': ?limit,
        'order': ?order,
      },
      context: context,
    );
    return (result as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> read(
    String model,
    List<int> ids,
    List<String> fields,
  ) async {
    if (ids.isEmpty) return [];
    final available = await existingFields(model, fields);
    final result = await callKw(model, 'read', args: [ids, available]);
    return (result as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<int> searchCount(String model, List<dynamic> domain) async {
    final result = await callKw(model, 'search_count', args: [domain]);
    return (result as num).toInt();
  }

  Future<int> create(
    String model,
    Map<String, dynamic> values, {
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(
      model,
      'create',
      args: [values],
      context: context,
    );
    return result is List
        ? (result.first as num).toInt()
        : (result as num).toInt();
  }

  Future<void> write(
    String model,
    List<int> ids,
    Map<String, dynamic> values, {
    Map<String, dynamic>? context,
  }) async {
    await callKw(model, 'write', args: [ids, values], context: context);
  }

  /// Fields of a model (cached). Returns an empty map when the model is not installed.
  Future<Map<String, dynamic>> fieldsOf(String model) async {
    final cached = _fieldsCache[model];
    if (cached != null) return cached;
    Map<String, dynamic> fields;
    try {
      final result = await callKw(
        model,
        'fields_get',
        kwargs: {
          'attributes': ['type', 'string', 'relation', 'selection', 'required'],
        },
      );
      fields = result is Map ? Map<String, dynamic>.from(result) : {};
    } on OdooException catch (error) {
      if (error.isSessionExpired || error.type == OdooErrorType.network) {
        rethrow;
      }
      fields = {};
    }
    _fieldsCache[model] = fields;
    return fields;
  }

  Future<bool> hasModel(String model) async =>
      (await fieldsOf(model)).isNotEmpty;

  /// Keeps only the requested fields that exist, so the app works on
  /// databases where an optional module is not installed.
  Future<List<String>> existingFields(String model, List<String> fields) async {
    if (fields.isEmpty) return fields;
    final all = await fieldsOf(model);
    if (all.isEmpty) return fields;
    return fields.where(all.containsKey).toList();
  }

  /// Odoo datetime string (UTC) for a local DateTime.
  static String toOdooDateTime(DateTime value) {
    final utc = value.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${utc.year}-${two(utc.month)}-${two(utc.day)} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}';
  }

  static String toOdooDate(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  /// Odoo UTC datetime string -> local DateTime.
  static DateTime? parseDateTime(dynamic value) {
    if (value is! String || value.isEmpty) return null;
    final normalized = value.contains('T')
        ? value
        : value.replaceFirst(' ', 'T');
    final parsed = DateTime.tryParse(
      value.length <= 10 ? normalized : '${normalized}Z',
    );
    return parsed?.toLocal();
  }
}

/// A file downloaded from Odoo.
class OdooFile {
  const OdooFile({required this.bytes, this.contentType = '', this.name});

  final List<int> bytes;
  final String contentType;
  final String? name;

  bool get isPdf =>
      contentType == 'application/pdf' ||
      (bytes.length > 4 && String.fromCharCodes(bytes.take(4)) == '%PDF');

  bool get isImage =>
      contentType.startsWith('image/') ||
      (bytes.length > 4 &&
          ((bytes[0] == 0x89 && bytes[1] == 0x50) || // png
              (bytes[0] == 0xFF && bytes[1] == 0xD8) || // jpeg
              (bytes[0] == 0x47 && bytes[1] == 0x49))); // gif

  bool get isText =>
      contentType.startsWith('text/') ||
      contentType == 'application/json' ||
      contentType == 'application/xml';
}
