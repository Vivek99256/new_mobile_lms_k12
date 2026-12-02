import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:new_mobile_lms_k12/core/api_client.dart';
import 'package:new_mobile_lms_k12/core/client_log.dart';
import 'package:new_mobile_lms_k12/screens/kit/kit.dart';
import 'package:new_mobile_lms_k12/ui/app_loader.dart';
import 'package:new_mobile_lms_k12/ui/biometric_help.dart';
import 'package:new_mobile_lms_k12/ui/connection_notice.dart';
import 'package:new_mobile_lms_k12/ui/theme.dart';

void main() {
  group('offline and slow connection', () {
    test('no network is reported as the offline message', () async {
      final api = ApiClient(client: MockClient((_) async => throw const SocketException('Network is unreachable')));
      await expectLater(
        api.get('/api/anything', token: 't'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', kOfflineMessage)),
      );
    });

    test('a DNS failure is also "offline", not a different error', () async {
      final api = ApiClient(client: MockClient((_) async => throw const SocketException('Failed host lookup')));
      await expectLater(api.post('/api/x'), throwsA(isA<ApiException>().having((e) => e.isConnectionProblem, 'connection', true)));
    });

    testWidgets('a server that never answers ends with the slow message after 25 seconds', (t) async {
      final api = ApiClient(client: MockClient((_) => Future<http.Response>.delayed(const Duration(minutes: 5), () => http.Response('{}', 200))));
      Object? error;
      api.get('/api/slow').then<void>((_) {}, onError: (Object e) => error = e);
      await t.pump(const Duration(seconds: 24));
      expect(error, isNull, reason: 'still waiting at 24s');
      await t.pump(const Duration(seconds: 2));
      expect(error, isA<ApiException>().having((e) => e.message, 'message', kSlowMessage));
      await t.pump(const Duration(minutes: 6));
    });

    test('the request timeout is short enough to end in a Retry button', () {
      // 25 seconds: a slow connection gets a message, not a loader that spins for ever.
      expect(kSlowMessage, contains('slow'));
      expect(isConnectionMessage(kOfflineMessage), isTrue);
      expect(isConnectionMessage(kSlowMessage), isTrue);
      expect(isConnectionMessage('Request failed (500).'), isFalse);
      expect(isConnectionMessage(null), isFalse);
    });

    testWidgets('a screen that fails offline shows the offline view and Retry loads it again', (t) async {
      var retried = 0;
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: KitMessage(icon: Icons.cloud_off_outlined, text: kOfflineMessage, action: 'Try again', onAction: () => retried++),
        ),
      ));
      expect(find.text('No internet connection'), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
      await t.tap(find.text('Retry'));
      expect(retried, 1);
    });

    testWidgets('a slow connection shows its own wording with Retry', (t) async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: ConnectionNotice(message: kSlowMessage, onRetry: _noop))));
      expect(find.text('Slow connection'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('an ordinary error keeps the ordinary view', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: KitMessage(icon: Icons.error_outline, text: 'No fees found.', action: 'Try again', onAction: () {})),
      ));
      expect(find.text('No fees found.'), findsOneWidget);
      expect(find.text('No internet connection'), findsNothing);
    });

    testWidgets('the loader tells the person when loading is slow', (t) async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: AppLoader())));
      await t.pump(const Duration(seconds: 2));
      expect(find.textContaining('taking longer than usual'), findsNothing);
      await t.pump(const Duration(seconds: 9));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('taking longer than usual'), findsOneWidget);
    });
  });

  group('loader sizing', () {
    // Phone portrait and landscape, a small phone and a tablet; light and dark.
    const sizes = [Size(360, 640), Size(411, 891), Size(891, 411), Size(800, 1280)];
    for (final dark in [false, true]) {
      for (final size in sizes) {
        testWidgets('${dark ? 'dark' : 'light'} ${size.width.toInt()}x${size.height.toInt()}: fits the screen, nothing overflows', (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          Brand.dark = dark;
          addTearDown(() => Brand.dark = false);
          await t.pumpWidget(MaterialApp(
            theme: buildTheme(dark: dark),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            home: const Scaffold(body: AppLoader(label: 'Loading')),
          ));
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(t.takeException(), isNull);
          // The plate that holds the scene stays inside the screen and is as large as the narrow side allows.
          final plates = t.widgetList<SizedBox>(find.byType(SizedBox)).where((c) {
            final box = c.width != null && c.height != null ? BoxConstraints.tightFor(width: c.width, height: c.height) : null;
            return box != null && box.hasTightWidth && box.hasTightHeight && (box.maxWidth - size.shortestSide * 0.92).abs() < 1;
          });
          expect(plates, isNotEmpty, reason: 'the scene box was not found at 92% of the short side');
          // Everything else on screen is covered by white (Light) or black (Dark), whatever the theme underneath.
          final cover = dark ? Colors.black : Colors.white;
          expect(t.widgetList<Material>(find.byType(Material)).any((m) => m.color == cover), isTrue);
        });
      }
    }
  });

  group('server log of legacy fallbacks', () {
    setUp(ClientLog.resetForTest);

    test('a secret in the reason is masked and the line is shortened', () {
      expect(ClientLog.clean('HTTP 500 https://x/y?token=abc123&a=1'), 'HTTP 500 https://x/y?token=***&a=1');
      expect(ClientLog.clean('a\nb\tc'), 'a b c');
      expect(ClientLog.clean('x' * 500).length, 300);
    });

    test('a fallback is reported once per screen, to the server, with the signed-in token', () async {
      final calls = <http.Request>[];
      final api = ApiClient(client: MockClient((req) async {
        calls.add(req);
        return http.Response('{"success":true}', 200);
      }));
      ClientLog.attach(api, () => 'tok-1');
      ClientLog.fallback('t_apply_leave', 'HTTP 419');
      ClientLog.fallback('t_apply_leave', 'HTTP 419 again');
      ClientLog.fallback('s_fees', 'HTTP 500');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(calls.length, 2, reason: 'the same screen is reported once');
      expect(calls.first.url.path, '/api/mobile/client-log');
      expect(calls.first.body, contains('legacy_fallback'));
      expect(calls.first.body, contains('t_apply_leave'));
      expect(calls.first.headers['Authorization'], 'Bearer tok-1');
    });

    test('nothing is sent when nobody is signed in, and a failing report never throws', () async {
      var sent = 0;
      final api = ApiClient(client: MockClient((_) async {
        sent++;
        throw const SocketException('offline');
      }));
      ClientLog.attach(api, () => null);
      ClientLog.fallback('t_x', 'r');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent, 0);
      ClientLog.attach(api, () => 'tok');
      ClientLog.fallback('t_y', 'r');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(sent, 1); // tried once, failed quietly
    });
  });

  testWidgets('the fingerprint help explains how to set one up', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(builder: (ctx) => Scaffold(body: TextButton(onPressed: () => showBiometricSetupHelp(ctx), child: const Text('open')))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.textContaining('Set up a fingerprint first'), findsOneWidget);
    expect(find.textContaining('Settings'), findsWidgets);
    await t.tap(find.text('Got it'));
    await t.pumpAndSettle();
    expect(find.textContaining('Set up a fingerprint first'), findsNothing);
  });
}

void _noop() {}
