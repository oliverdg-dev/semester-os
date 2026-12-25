import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'adaptive_dialogs.dart';

/// Copy of the unsaved-changes prompt (UX_FLOWS §4).
abstract final class DiscardChangesCopy {
  static const title = 'Discard changes?';
  static const message = "Your changes haven't been saved.";
  static const keepEditing = 'Keep editing';
  static const discard = 'Discard';
}

/// Asks whether to throw away unsaved edits. Resolves true only on
/// "Discard"; "Keep editing" (or dismissing the dialog) keeps the form as it
/// is.
Future<bool> confirmDiscardChanges(BuildContext context) => showConfirmDialog(
  context,
  title: DiscardChangesCopy.title,
  message: DiscardChangesCopy.message,
  confirmLabel: DiscardChangesCopy.discard,
  cancelLabel: DiscardChangesCopy.keepEditing,
);

/// Wraps a form so that leaving it with unsaved edits asks "Discard
/// changes?" first (every form: task, quick add, subject, planning defaults).
///
/// - Android back and predictive back, the iOS and Android back buttons and a
///   tap outside a sheet go through `PopScope`, which turns the pop into the
///   prompt while [hasChanges] is true.
/// - Flutter turns the iOS edge swipe off for a route that vetoes pops, so
///   with edits on iOS the left edge carries its own swipe detector that opens
///   the same prompt instead of silently doing nothing.
/// - With no edits nothing is intercepted: the route pops as usual.
///
/// After a save, set [hasChanges] to false before popping.
class UnsavedChangesGuard extends StatefulWidget {
  const UnsavedChangesGuard({
    super.key,
    required this.hasChanges,
    required this.child,
  });

  final bool hasChanges;
  final Widget child;

  static final _mounted = <_UnsavedChangesGuardState>{};

  /// Whether a form with unsaved edits is on a page of [navigator]. For what
  /// removes pages without popping them, which `PopScope` never hears of.
  static bool hasUnsavedIn(NavigatorState navigator) => _mounted.any(
    (s) => s.widget.hasChanges && Navigator.of(s.context) == navigator,
  );

  /// Whether any form, on any tab or page, has unsaved edits. For what would
  /// remove them all.
  static bool get hasAnyUnsaved => _mounted.any((s) => s.widget.hasChanges);

  @override
  State<UnsavedChangesGuard> createState() => _UnsavedChangesGuardState();
}

class _UnsavedChangesGuardState extends State<UnsavedChangesGuard> {
  /// A prompt is already open: further back presses wait for its answer.
  bool _asking = false;

  /// Horizontal travel of the edge swipe in progress, towards the trailing
  /// side (the back direction) positive.
  double _swipe = 0;

  static const _edgeWidth = 24.0;
  static const _swipeDistance = 48.0;

  @override
  void initState() {
    super.initState();
    UnsavedChangesGuard._mounted.add(this);
  }

  @override
  void dispose() {
    UnsavedChangesGuard._mounted.remove(this);
    super.dispose();
  }

  Future<void> _confirmLeave() async {
    if (_asking) return;
    _asking = true;
    try {
      final discard = await confirmDiscardChanges(context);
      if (discard && mounted) Navigator.of(context).pop();
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final guarded = PopScope<Object?>(
      canPop: !widget.hasChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: widget.child,
    );
    final edgeSwipe =
        isCupertinoPlatform(Theme.of(context).platform) && widget.hasChanges;
    final towardsEnd = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    // The Stack is always there so the form's state survives the first edit.
    return Stack(
      children: [
        // Not Positioned.fill: a sheet must stay as tall as its content.
        guarded,
        if (edgeSwipe)
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: _edgeWidth,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _swipe = 0,
              onHorizontalDragUpdate: (d) => _swipe += d.delta.dx * towardsEnd,
              onHorizontalDragEnd: (_) {
                if (_swipe >= _swipeDistance) _confirmLeave();
                _swipe = 0;
              },
              onHorizontalDragCancel: () => _swipe = 0,
            ),
          ),
      ],
    );
  }
}
