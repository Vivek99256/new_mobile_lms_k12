import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api_client.dart';

/// Tells the server about things only the phone can see, so they are visible to the people who run the school's
/// system and not just in a debug print on one device.
///
/// Today that is one thing: a screen fell back from the newer API call to the legacy one. Reports are best effort and
/// never block or break the screen: a failed report is dropped, the same screen is reported once per app session, and a
/// session sends at most [_maxPerSession] of them. Nothing is sent until someone is signed in.
class ClientLog {
  ClientLog._();

  static const _maxPerSession = 40;

  static ApiClient? _api;
  static String? Function()? _token;
  static String? _version;
  static final Set<String> _sent = {};

  /// Wires the reporter to the app's client and to the current session's token. Called once from main().
  static void attach(ApiClient api, String? Function() token) {
    _api = api;
    _token = token;
  }

  /// A screen used its legacy call after the newer one failed ([reason] is the failure, shortened and cleaned).
  static void fallback(String screen, Object reason) {
    final text = _clean('$reason');
    if (kDebugMode) debugPrint('api-migration: $screen fell back to legacy: $text');
    _report('legacy_fallback', screen, text);
  }

  static void _report(String event, String screen, String reason) {
    final api = _api;
    final token = _token?.call();
    if (api == null || token == null || token.isEmpty) return;
    if (_sent.length >= _maxPerSession || !_sent.add('$event|$screen')) return;
    () async {
      try {
        _version ??= await _appVersion();
        await api.post(
          '/api/mobile/client-log',
          body: {
            'event': event,
            'screen': screen.length > 120 ? screen.substring(0, 120) : screen,
            'reason': reason,
            'app_version': _version,
            'platform': defaultTargetPlatform.name,
          },
          token: token,
        );
      } catch (_) {
        // A report that cannot be sent is not worth a second failure on the user's screen.
      }
    }();
  }

  /// "1.0.2+4"; empty when the platform cannot say. A report is still worth sending without it.
  static Future<String> _appVersion() async {
    try {
      final p = await PackageInfo.fromPlatform();
      return '${p.version}+${p.buildNumber}';
    } catch (_) {
      return '';
    }
  }

  /// One short line with no secret in it: a token or ticket in a URL is masked, and the text is cut to 300 characters.
  @visibleForTesting
  static String clean(String s) => _clean(s);

  static String _clean(String s) {
    final oneLine = s
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAllMapped(RegExp(r'(token|ticket|pin|otp|password)=[^&\s]+', caseSensitive: false), (m) => '${m[1]}=***');
    return oneLine.length > 300 ? oneLine.substring(0, 300) : oneLine;
  }

  @visibleForTesting
  static void resetForTest() {
    _api = null;
    _token = null;
    _sent.clear();
  }
}
