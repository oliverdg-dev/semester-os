import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Escape on a sheet does what its Cancel button does. A Cupertino sheet has no
/// Escape of its own. While [onCancel] is null (a save is running) the key is
/// swallowed, a held key counts once, and a sheet already closing ignores it.
/// A text field's cut and paste menu closes first.
///
/// It takes the raw key: a `DismissIntent` from a field stops at the Scaffold
/// of the iOS sheet (its drawer action), and never gets this far.
class EscapeCancels extends StatelessWidget {
  const EscapeCancels({super.key, required this.onCancel, required this.child});

  final VoidCallback? onCancel;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusScope(
    // A scope, not a node: a field that gives up the focus (Done on the
    // keyboard) leaves it here, so the key still arrives.
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      if (event is! KeyDownEvent) return KeyEventResult.handled;
      final field = FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>();
      // The one way to ask whether the menu is open.
      // ignore: invalid_use_of_visible_for_testing_member
      if (field?.selectionOverlay?.toolbarIsVisible ?? false) {
        field!.hideToolbar(false);
      } else if (ModalRoute.of(context)?.isCurrent ?? true) {
        onCancel?.call();
      }
      return KeyEventResult.handled;
    },
    child: child,
  );
}
