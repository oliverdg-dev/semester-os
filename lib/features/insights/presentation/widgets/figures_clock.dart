import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_limits.dart';
import '../../../../core/time/zone_converter.dart';
import '../../../../core/widgets/clock_builder.dart';
import '../../../sessions/application/session_providers.dart';
import '../../application/insights_providers.dart';
import '../../domain/insights_figures.dart';

/// Keeps the figures right under [child] as time passes: wrap every screen
/// that shows them. One timer, on the next instant a session changes one or
/// after [AppLimits.figuresMaxWait], stopped while the screen is hidden and
/// caught up when it shows again.
class FiguresClock extends ConsumerWidget {
  const FiguresClock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // New sessions move the next instant.
    ref.watch(studySessionsProvider);
    void refresh() => ref.read(figuresTickProvider.notifier).bump();
    return ClockBuilder(
      wake: (now) {
        final nowMs = now.toUtc().millisecondsSinceEpoch;
        return math.min(
          nextFiguresChangeUtcMs(
            ref.read(studySessionsProvider).value ?? const [],
            nowUtcMs: nowMs,
            zone: ref.read(zoneConverterProvider),
          ),
          nowMs + AppLimits.figuresMaxWait.inMilliseconds,
        );
      },
      onTick: (_) => refresh(),
      onShown: refresh,
      builder: (context, _) => child,
    );
  }
}
