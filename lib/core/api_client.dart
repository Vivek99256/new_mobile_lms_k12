import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException, TlsException;

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;

import 'config.dart';

/// What the person sees when the phone has no internet (no network, no route to the server, DNS failure).
const kOfflineMessage = "You're offline. Check your internet connection and try again.";

/// What the person sees when the network is there but too slow: the server did not answer in time.
const kSlowMessage = 'The connection is slow and the server did not answer in time. Try again.';

/// True for the two messages above, so a screen can show an "offline" / "slow connection" view with a Retry button
/// instead of a generic error.
bool isConnectionMessage(String? text) => text == kOfflineMessage || text == kSlowMessage;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  /// The request never reached the server, or the server did not answer in time.
  bool get isConnectionProblem => isConnectionMessage(message);

  @override
  String toString() => message;
}

/// Thin JSON client for the Laravel ERP. Authenticated calls send the JWT both
/// as a bearer header and as `token`, which is how the legacy `api.session`
/// middleware (GenTux JwtToken) looks for it.
/// True only for the ERP's own host. Exact match, so `erp.example.com.evil.net` and
/// `evil-erp.example.com` do not pass.
@visibleForTesting
bool isTrustedErpHost(String host, {String? apiBase}) {
  final trusted = Uri.tryParse(apiBase ?? AppConfig.apiBase)?.host.toLowerCase();
  return trusted != null && trusted.isNotEmpty && host.toLowerCase() == trusted;
}

class ApiClient {
  ApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  // A slow connection should end in a message with a Retry button, not in a loader that never stops.
  static const _timeout = Duration(seconds: 25);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic> body = const {},
    String? token,
  }) async {
    final payload = {...body, 'token': ?token};
    return _send(() => _client.post(
          Uri.parse('${AppConfig.apiBase}$path'),
          headers: _headers(token),
          body: jsonEncode(payload),
        ));
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String> query = const {},
    String? token,
  }) async {
    final uri = Uri.parse('${AppConfig.apiBase}$path').replace(queryParameters: {
      ...query,
      // The token travels in the Authorization header only: a token in the URL lands in server logs.
    });
    return _send(() => _client.get(uri, headers: _headers(token)));
  }

  /// Any method against a path on the ERP or an absolute URL. `query` is always sent in
  /// the URL (the ERP's `type=API&sub_institute_id=..` convention); `body`, when given,
  /// is sent as JSON.
  Future<Map<String, dynamic>> request(
    String method,
    String pathOrUrl, {
    Map<String, String> query = const {},
    Map<String, dynamic>? body,
    String? token,
  }) {
    final isAbsolute = RegExp(r'^https?://', caseSensitive: false).hasMatch(pathOrUrl);
    final base = Uri.parse(isAbsolute ? pathOrUrl : '${AppConfig.apiBase}$pathOrUrl');
    // The session token and the user's ids go with every request, so an absolute URL (which a
    // menu or page row can supply) may only point back at the ERP host, never at a third party.
    if (isAbsolute && token != null && !isTrustedErpHost(base.host)) {
      return Future.error(ApiException('This link points to an address the app does not trust.'));
    }
    final uri = base.replace(queryParameters: {...base.queryParameters, ...query});
    final headers = _headers(token);
    final encoded = body == null ? null : jsonEncode(body);
    return _send(() {
      switch (method.toUpperCase()) {
        case 'GET':
          return _client.get(uri, headers: headers);
        case 'PUT':
          return _client.put(uri, headers: headers, body: encoded);
        case 'PATCH':
          return _client.patch(uri, headers: headers, body: encoded);
        case 'DELETE':
          return _client.delete(uri, headers: headers, body: encoded);
        default:
          return _client.post(uri, headers: headers, body: encoded ?? '{}');
      }
    });
  }

  Map<String, String> _headers(String? token) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': ?(token == null ? null : 'Bearer $token'),
      };

  Future<Map<String, dynamic>> _send(Future<http.Response> Function() call) async {
    final http.Response res;
    try {
      res = await call().timeout(_timeout);
    } on TimeoutException {
      throw ApiException(kSlowMessage);
    } catch (e, st) {
      throw transportError(e, st);
    }

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(res.body);
      data = decoded is Map<String, dynamic> ? decoded : {'data': decoded};
    } catch (_) {
      throw ApiException('The server returned an unexpected response.', statusCode: res.statusCode);
    }

    if (res.statusCode >= 400) {
      throw ApiException(
        (data['message'] ?? 'Request failed (${res.statusCode}).').toString(),
        statusCode: res.statusCode,
      );
    }
    return data;
  }
}

/// Turns a transport-level failure into a message that says what went wrong, and logs the
/// raw error so it shows in `flutter run` / logcat. A real "no network" stays friendly;
/// anything else (TLS, DNS, a bug while building the request) is no longer disguised as one.
ApiException transportError(Object error, [StackTrace? stack]) {
  // Only in debug builds, and with any token in the URL masked: the error text names the full request URL.
  if (kDebugMode) {
    final masked = '$error'.replaceAllMapped(RegExp(r'(token=)[^&\s]+', caseSensitive: false), (m) => '${m[1]}***');
    debugPrint('Network call failed: ${error.runtimeType}: $masked');
  }
  if (stack != null && kDebugMode) debugPrint('$stack');
  if (error is HandshakeException || error is TlsException) {
    return ApiException('A secure connection could not be made. Check the date and time on this device.');
  }
  if (error is SocketException) {
    // No network, no route, or the address cannot be looked up: all of them mean "this phone is not online".
    return ApiException(kOfflineMessage);
  }
  if (error is http.ClientException) {
    return ApiException('The connection was interrupted. Try again.');
  }
  return ApiException('Something went wrong while contacting the server (${error.runtimeType}).');
}
