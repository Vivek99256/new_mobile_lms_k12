import 'package:flutter/material.dart';

import '../core/api_client.dart';
import 'theme.dart';

/// The offline / slow-connection view with a Retry button, shown wherever a screen could not load because of the
/// connection. Screens keep their own error text; this is what they show when that text is [kOfflineMessage] or
/// [kSlowMessage] (see [isConnectionMessage]).
class ConnectionNotice extends StatelessWidget {
  const ConnectionNotice({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final slow = message == kSlowMessage;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Brand.primary.withValues(alpha: 0.10),
              ),
              child: Icon(
                slow ? Icons.network_check_rounded : Icons.wifi_off_rounded,
                size: 40,
                color: Brand.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              slow ? 'Slow connection' : 'No internet connection',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Brand.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              slow
                  ? 'The server is taking too long to answer. Move to a better signal, then try again.'
                  : 'Check that Wi-Fi or mobile data is on, then try again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: Brand.ink2),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
