import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// Explains how to add a fingerprint or Face ID to the phone, for someone who tapped "turn on biometrics" on a phone
/// that has none set up. The wording follows the phone: Face ID steps on an iPhone, fingerprint steps on Android.
Future<void> showBiometricSetupHelp(BuildContext context) {
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  final steps = ios
      ? const [
          'Open the Settings app.',
          'Tap Face ID & Passcode (or Touch ID & Passcode).',
          'Set up Face ID or add a fingerprint.',
          'Come back here and tap the key again.',
        ]
      : const [
          'Open the Settings app.',
          'Go to Security (or Biometrics and security).',
          'Tap Fingerprint or Face unlock and add yours. The phone may ask you to set a screen lock first.',
          'Come back here and tap the key again.',
        ];
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        ios ? 'Set up Face ID first' : 'Set up a fingerprint first',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This phone has no ${ios ? 'Face ID or fingerprint' : 'fingerprint or face'} saved yet, so the app cannot use it to sign you in.',
            style: TextStyle(height: 1.4, color: Brand.ink2),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: TextStyle(fontWeight: FontWeight.w700, color: Brand.primary),
                    ),
                  ),
                  Expanded(child: Text(steps[i], style: const TextStyle(height: 1.35))),
                ],
              ),
            ),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it'))],
    ),
  );
}
