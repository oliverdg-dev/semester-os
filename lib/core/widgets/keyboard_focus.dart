import 'package:flutter/material.dart';

import '../../app/theme/tokens.dart';

/// The 2 dp accent ring for a control that takes keyboard focus and draws
/// nothing of its own for it.
class FocusRing extends StatelessWidget {
  const FocusRing({super.key, required this.show, required this.child});

  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: const BorderRadius.all(Radii.chip),
      border: show
          ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
          : null,
    ),
    child: child,
  );
}

/// Makes [child] a keyboard stop: Tab reaches it, Enter and Space call
/// [onActivate], and it wears a [FocusRing] while it has the focus. Pointer
/// and screen reader handling stay the child's.
class KeyboardTarget extends StatefulWidget {
  const KeyboardTarget({
    super.key,
    required this.onActivate,
    required this.child,
  });

  final VoidCallback onActivate;
  final Widget child;

  @override
  State<KeyboardTarget> createState() => _KeyboardTargetState();
}

class _KeyboardTargetState extends State<KeyboardTarget> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          widget.onActivate();
          return null;
        },
      ),
    },
    onShowFocusHighlight: (on) => setState(() => _focused = on),
    child: FocusRing(show: _focused, child: widget.child),
  );
}
