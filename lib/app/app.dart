import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/time/recompute_service.dart';
import '../core/widgets/attention_banner.dart';
import '../core/widgets/undo_snackbar.dart';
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
