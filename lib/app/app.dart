import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/time/recompute_service.dart';
import '../core/widgets/attention_banner.dart';
import '../core/widgets/undo_snackbar.dart';
import '../features/backup/application/backup_providers.dart';
import '../features/backup/presentation/backup_screen.dart' show BackupCopy;
import '../features/onboarding/application/onboarding_providers.dart';
import '../features/planner/application/plan_attention.dart';
import '../features/settings/application/settings_providers.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class SemesterOsApp extends ConsumerStatefulWidget {
  const SemesterOsApp({super.key, this.router});

  /// Tests may inject a router; the app builds its own.
  final GoRouter? router;

  @override
  ConsumerState<SemesterOsApp> createState() => _SemesterOsAppState();
}

class _SemesterOsAppState extends ConsumerState<SemesterOsApp> {
  GoRouter? _router;

  @override
  void initState() {
    super.initState();
    // Started here, not by a screen, so the banner's triggers and the
    // resume / date / zone recompute run whichever tab is open (they only
    // exist while something reads them).
    ref.read(planAttentionProvider);
    ref.read(lifecycleRecomputeProvider);
    FocusManager.instance.addListener(_showFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_showFocus);
    if (widget.router == null) _router?.dispose();
    super.dispose();
  }

  FocusNode? _focused;
  bool _saidRestored = false;

  /// After an import the app starts over; this tells the student why.
  void _sayRestored(GoRouter router) {
    if (_saidRestored || !ref.read(restoredProvider)) return;
    _saidRestored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        showConfirmationSnackBar(context, BackupCopy.restored);
      }
    });
  }

  /// Keeps the control the keyboard is on in sight, on every screen. Flutter's
  /// own traversal scrolls one way only, so a wrap from the last control to the
  /// first, a pinned bar, or focus handed to a section that moved would leave
  /// it off screen.
  void _showFocus() {
    final node = FocusManager.instance.primaryFocus;
    if (identical(node, _focused)) return;
    _focused = node;
    // A tap or a screen reader needs no help, and a page must not jump then.
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional ||
        node == null ||
        node is FocusScopeNode) {
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        // Focus first: a node that lost it may have lost its widget too (a
        // held Escape closes the question it has just opened), and asking a
        // gone widget for its box asserts.
        if (!node.hasPrimaryFocus) return;
        final box = node.context?.findRenderObject();
        if (box != null && box.attached) box.showOnScreen();
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    // Cleared attention may be announced again when it comes back, whichever
    // tab is open then.
    ref.listen(planAttentionProvider, (_, next) {
      if (next.needsAttention) return;
      ref.read(bannerAnnouncementsProvider).forget(BannerSubject.planAttention);
    });
    // The first location depends on whether onboarding is needed, which the
    // database answers; until it has, a blank page (a few milliseconds).
    final gate = widget.router == null
        ? ref.watch(onboardingGateProvider).value
        : null;
    final router = _router ??=
        widget.router ??
        (gate == null
            ? null
            : buildRouter(undo: ref.read(undoRegistryProvider), gate: gate));
    final themeMode = ref.watch(themeModeProvider);
    if (router == null) {
      return MaterialApp(
        title: 'SemesterOS',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: themeMode,
        home: const Scaffold(),
      );
    }
    _sayRestored(router);
    return MaterialApp.router(
      title: 'SemesterOS',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) => AppScaffoldMessenger(child: child!),
    );
  }
}
