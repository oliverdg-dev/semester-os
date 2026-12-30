import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'error_state.dart';

/// Renders an [AsyncValue] with the app's state rules (DESIGN_SYSTEM §11):
/// nothing for loads under ~150 ms, then a progress indicator; ErrorState on
/// failure; [data] otherwise.
class AsyncValueView<T> extends StatelessWidget {
  const AsyncValueView({
    super.key,
    required this.value,
    required this.data,
    this.onRetry,
    this.goToToday = false,
    this.gutter = true,
  });

  final AsyncValue<T> value;
  final Widget Function(T value) data;
  final VoidCallback? onRetry;
  final bool goToToday;
  final bool gutter;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: data,
      error: (error, _) => ErrorState(
        error: error,
        onRetry: onRetry,
        goToToday: goToToday,
        gutter: gutter,
      ),
      loading: () => const DelayedProgress(),
    );
  }
}

/// A progress indicator that stays invisible for the first 150 ms, so quick
/// local reads never flash a spinner. It holds its own size from the first
/// frame, so nothing moves when it appears, and it is one live region: a
/// screen reader says "Loading" once, when the spinner shows.
class DelayedProgress extends StatefulWidget {
  const DelayedProgress({super.key});

  @override
  State<DelayedProgress> createState() => _DelayedProgressState();
}

class _DelayedProgressState extends State<DelayedProgress> {
  static const _delay = Duration(milliseconds: 150);
  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 48,
      child: _visible
          ? Semantics(
              liveRegion: true,
              child: const Center(
                child: CircularProgressIndicator(semanticsLabel: 'Loading'),
              ),
            )
          : null,
    ),
  );
}
