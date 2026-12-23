import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../time/clock_provider.dart';

/// Builds from the app clock and wakes itself at the instant [wake] names, with
/// one timer at a time. The timer exists only while the widget is on screen
/// (its tab is the visible one, see [TickerMode]) and the app is in the
/// foreground, so a hidden tab or a backgrounded app costs nothing; coming
/// back rebuilds at once with the time then. [wake] returning null means
/// nothing is due, so no timer runs at all (a paused session, an idle day).
///
/// Nothing is written per tick: the builder derives what it shows from "now".
class ClockBuilder extends ConsumerStatefulWidget {
  const ClockBuilder({
    super.key,
    required this.wake,
    required this.builder,
    this.onTick,
    this.onShown,
  });

  /// The next instant to rebuild at, as UTC epoch milliseconds, or null.
  final int? Function(DateTime now) wake;

  final Widget Function(BuildContext context, DateTime now) builder;

  /// Runs on every wake, before the rebuild (not on the rebuilds a parent
  /// causes).
  final void Function(DateTime now)? onTick;

  /// Runs after the frame in which a hidden page is visible again: the timer
  /// was stopped meanwhile, so whatever it would have refreshed is due.
  final VoidCallback? onShown;

  @override
  ConsumerState<ClockBuilder> createState() => _ClockBuilderState();
}

class _ClockBuilderState extends ConsumerState<ClockBuilder>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _visible = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible != _visible) {
      _visible = visible;
      if (!visible) _stop();
      if (visible && widget.onShown != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onShown!();
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      setState(() {}); // the time moved while away: show it now
    } else {
      _stop();
    }
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _arm(DateTime now) {
    _stop();
    if (!_visible || !_foreground) return;
    final at = widget.wake(now);
    if (at == null) return;
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    _timer = Timer(Duration(milliseconds: math.max(1, at - nowMs)), _fire);
  }

  void _fire() {
    _timer = null;
    if (!mounted) return;
    widget.onTick?.call(ref.read(clockProvider).now());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider).now();
    // One timer per build, replaced on the next: no timer outlives its answer.
    _arm(now);
    return widget.builder(context, now);
  }
}
