import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/time/recompute_service.dart';
import '../core/widgets/undo_snackbar.dart';
import '../features/planner/application/plan_attention.dart';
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
  late final GoRouter _router =
      widget.router ?? buildRouter(undo: ref.read(undoRegistryProvider));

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
    return MaterialApp.router(
      title: 'SemesterOS',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      routerConfig: _router,
      builder: (context, child) => AppScaffoldMessenger(child: child!),
    );
  }
}
