import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import 'theme.dart';

/// The app's loading state: a full-screen study scene (graduation cap, books, flask).
///
/// While it is on screen it covers the WHOLE screen (app bar and bottom bar included) with white in Light mode
/// and black in Dark mode, so nothing else shows through while data loads. It is drawn in the root overlay, so a
/// screen only has to put an `AppLoader()` where its content would be.
///
/// It only covers the screen while the widget is actually in view: not while its route is under another screen,
/// and not on a tab that is kept alive off-screen. It stands still when the phone has animations turned off, and
/// falls back to a plain spinner if the animation file cannot be read, so a loading screen is never blank.
class AppLoader extends StatefulWidget {
  const AppLoader({super.key, this.label});

  /// Optional line under the animation ("Loading your modules...").
  final String? label;

  @override
  State<AppLoader> createState() => _AppLoaderState();
}

class _AppLoaderState extends State<AppLoader> {
  final _portal = OverlayPortalController();
  bool _active = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inView =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    _active = inView;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_active && !_portal.isShowing) {
        _portal.show();
      } else if (!_active && _portal.isShowing) {
        _portal.hide();
      }
    });
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayLocation: OverlayChildLocation.rootOverlay,
    overlayChildBuilder: (overlayContext) => Positioned.fill(
      child: _LoaderScreen(label: widget.label, owner: context),
    ),
    child: const SizedBox.shrink(),
  );
}

class _LoaderScreen extends StatefulWidget {
  const _LoaderScreen({required this.owner, this.label});
  final BuildContext owner;
  final String? label;

  /// How long a load may take before the loader says so (a slow connection), instead of spinning in silence.
  static const slowAfter = Duration(seconds: 8);

  @override
  State<_LoaderScreen> createState() => _LoaderScreenState();
}

class _LoaderScreenState extends State<_LoaderScreen> {
  // The scene is drawn for a light ground. For Dark mode it is the same scene with its navy parts (the cap, the lines on
  // the paper, the flask's base) lightened, so it shows on plain black with no light panel behind it.
  static const _asset = 'assets/animations/education_loader.json';
  static const _assetDark = 'assets/animations/education_loader_dark.json';

  Timer? _slowTimer;
  bool _slow = false;

  BuildContext get owner => widget.owner;
  String? get label => widget.label;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(_LoaderScreen.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Brand.dark;
    final media = MediaQuery.of(context);
    final side = media.size.shortestSide;
    // The scene fills about three quarters of its canvas, so a canvas a little wider than the screen puts the scene at
    // about 80% of the width: clearly larger than before, and nowhere near the edges.
    final canvas = side * 1.06;
    final canBack = owner.mounted && Navigator.canPop(owner);

    return Semantics(
      label: label ?? 'Loading',
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: media.disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 180),
        builder: (_, v, child) => Opacity(opacity: v, child: child),
        child: Material(
          color: dark ? Colors.black : Colors.white,
          child: Stack(
            children: [
              Center(
                // Scrolls only when the screen is too short to hold the scene and the slow-connection note (landscape).
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: side * 0.92,
                        height: side * 0.92,
                        child: OverflowBox(
                          minWidth: 0,
                          minHeight: 0,
                          maxWidth: canvas,
                          maxHeight: canvas,
                          child: Lottie.asset(
                            dark ? _assetDark : _asset,
                            width: canvas,
                            height: canvas,
                            fit: BoxFit.contain,
                            animate: !media.disableAnimations,
                            repeat: true,
                            errorBuilder: (context, error, stack) =>
                                const Center(
                                  child: SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 3,
                                    ),
                                  ),
                                ),
                          ),
                        ),
                      ),
                      if (label != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          label!,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            color: dark ? Colors.white70 : Brand.ink3,
                          ),
                        ),
                      ],
                      if (_slow) ...[
                        const SizedBox(height: 14),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            'This is taking longer than usual. Check your internet connection. If it does not load, you will get a Retry button.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: dark ? Colors.white70 : Brand.ink2,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (canBack)
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: IconButton(
                      tooltip: 'Back',
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: dark ? Colors.white : Brand.ink,
                      ),
                      onPressed: () => Navigator.maybePop(owner),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
