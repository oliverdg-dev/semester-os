import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/dev/dev_tools.dart';
import '../core/errors/error_log.dart';
import '../core/time/recompute_service.dart';
import '../core/widgets/attention_banner.dart';
import '../core/widgets/undo_snackbar.dart';
import '../features/backup/application/backup_providers.dart';
import '../features/backup/presentation/backup_screen.dart' show BackupCopy;
import '../features/onboarding/application/onboarding_providers.dart';
import '../features/planner/application/plan_attention.dart';
import '../features/planner/application/plan_providers.dart';
import '../features/reminders/application/reminder_providers.dart';
import '../features/reminders/domain/reminder.dart';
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
    ref.read(reminderServiceProvider);
    FocusManager.instance.addListener(_showFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_showFocus);
    _taps?.cancel();
    if (widget.router == null) _router?.dispose();
    super.dispose();
  }

  StreamSubscription<String>? _taps;
  bool _openingReminder = false;

  /// Reminder taps, from the first frame of the app itself: recovery has no
  /// app, so nothing is taken there.
  void _followReminders(GoRouter router) {
    if (_taps != null) return;
    final scheduler = ref.read(reminderSchedulerProvider);
    _taps = scheduler.taps.listen((payload) => _openReminder(router, payload));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final payload = await scheduler.takeLaunchPayload();
        if (payload != null) await _openReminder(router, payload);
      } on Object catch (error, stack) {
        if (mounted) ref.read(errorLogProvider).record(error, stack);
      }
    });
  }

  /// Opens the session a reminder names, else Today. The payload is untrusted
  /// and never logged. Onboarding has nothing to open.
  Future<void> _openReminder(GoRouter router, String payload) async {
    if (!mounted || _openingReminder) return;
    if (widget.router == null &&
        (ref.read(onboardingGateProvider).value?.needed ?? true)) {
      return;
    }
    _openingReminder = true;
    try {
      final session = isSessionPayload(payload)
          ? await ref.read(studySessionRepositoryProvider).find(payload)
          : null;
      if (!mounted) return;
      await goToTabRoot(
        router,
        Routes.today,
        onGo: session == null ? null : () => Routes.sessionDetail(Routes.today),
        pathParameters: {if (session != null) 'id': session.id},
      );
    } on Object catch (error, stack) {
      if (mounted) ref.read(errorLogProvider).record(error, stack);
    } finally {
      _openingReminder = false;
    }
  }

  FocusNode? _focused;
  bool _saidRestored = false;

  /// After an import the app starts over; this tells the student why. So does
  /// the Developer menu.
  void _sayRestored(GoRouter router) {
    if (_saidRestored) return;
    final message = ref.read(restoredProvider)
        ? BackupCopy.restored
        : kDebugMode
        ? ref.read(devHostProvider)?.notice
        : null;
    if (message == null) return;
    _saidRestored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        showConfirmationSnackBar(context, message);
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
    // Listened to, or Riverpod pauses the service's own listeners.
    ref.listen(reminderServiceProvider, (_, _) {});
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
    _followReminders(router);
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
