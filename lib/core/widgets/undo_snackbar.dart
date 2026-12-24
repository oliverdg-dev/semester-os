import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../domain/undo_token.dart';
import '../errors/error_log.dart';
import '../errors/failure.dart';
import 'failure_feedback.dart';

/// The one registry of in-memory undo tokens (ARCHITECTURE §8). Navigation
/// expires it (see `buildRouter`), so Undo is only possible right after the
/// delete, on the screen that made it.
final undoRegistryProvider = Provider<UndoRegistry>((ref) => UndoRegistry());

/// How long the Undo snackbar stays (UX_FLOWS §4).
const undoSnackBarDuration = Duration(seconds: 10);

/// FAB (56) plus its margins, kept clear of the snackbar on Android.
const double _fabClearance = 56 + Space.lg * 2;

/// The app's [ScaffoldMessenger]: the stock one, plus whether a snackbar is
/// showing, so layouts can move out of its way ([SnackBarPresence]). Raw
/// `showSnackBar` calls count as well as the helpers below.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppMessengerState();
}

class _AppMessengerState extends ScaffoldMessengerState {
  final _showing = ValueNotifier<bool>(false);

  /// Snackbars shown and not yet closed, oldest first (the first is on screen).
  final _live = <Object>[];

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final controller = super.showSnackBar(
      snackBar,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
    _live.add(controller);
    _showing.value = true;
    controller.closed.then((_) {
      _live.remove(controller);
      if (mounted) _showing.value = _live.isNotEmpty;
    });
    return controller;
  }

  @override
  void clearSnackBars() {
    // The queued snackbars are dropped without ever closing: forget them here,
    // or the page would stay out of the way of a bar that never comes.
    if (_live.length > 1) _live.removeRange(1, _live.length);
    super.clearSnackBars();
  }

  @override
  void dispose() {
    _showing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SnackBarPresence(notifier: _showing, child: super.build(context));
}

/// Whether a snackbar is showing under the app's [AppScaffoldMessenger].
class SnackBarPresence extends InheritedNotifier<ValueNotifier<bool>> {
  const SnackBarPresence({
    super.key,
    required ValueNotifier<bool> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SnackBarPresence>()
          ?.notifier
          ?.value ??
      false;
}

/// Lays [child] (the page area of the shell) out above a showing snackbar by
/// the snackbar's own measured height, so the page ends where the bar begins:
/// nothing at the bottom of a page (Accept, a form's last button) sits under
/// it, and what does not fit scrolls. Without a snackbar it adds nothing. The
/// floating bar sits at the bottom of the page area, so its height is the
/// overlap, whatever the text size, the width, the keyboard or the action.
class SnackBarReflow extends StatefulWidget {
  const SnackBarReflow({super.key, required this.child});

  final Widget child;

  @override
  State<SnackBarReflow> createState() => _SnackBarReflowState();
}

class _SnackBarReflowState extends State<SnackBarReflow> {
  double _inset = 0;
  var _tries = 0;
  var _showing = false;

  /// The snackbar now in the shell's Scaffold, or null before it is built.
  /// This widget's own subtree is skipped: a snackbar is a sibling of the
  /// page, never inside it.
  Element? _bar() {
    final scaffold = context.findAncestorStateOfType<ScaffoldState>();
    final own = context as Element;
    Element? found;
    void visit(Element element) {
      if (found != null || identical(element, own)) return;
      if (element.widget is SnackBar) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    (scaffold?.context as Element?)?.visitChildren(visit);
    return found;
  }

  /// The bar's full height. It grows into place inside an `Align` with a
  /// height factor; that Align's child already has the final size, so the page
  /// need not wait for the animation to end.
  double? _fullHeight(Element bar) {
    double? full;
    void visit(Element element) {
      if (full != null) return;
      final widget = element.widget;
      if (widget is Align && widget.heightFactor != null) {
        final box = element.renderObject;
        final child = box is RenderShiftedBox ? box.child : null;
        if (child != null && child.hasSize) full = child.size.height;
        return;
      }
      element.visitChildren(visit);
    }

    // With a screen reader on the bar has no such Align; the first one found
    // would be the one around Undo.
    if (!MediaQuery.accessibleNavigationOf(context)) bar.visitChildren(visit);
    if (full != null) return full;
    final box = bar.renderObject;
    return box is RenderBox && box.hasSize ? box.size.height : null;
  }

  /// How far the bar, when fully grown, reaches up into this widget: the bar
  /// rests on the bottom of the Scaffold's body area (its bottom margin and
  /// any bottom bar included), so its top edge is that bottom minus its height.
  double? _overlap(Element bar) {
    final height = _fullHeight(bar);
    final box = bar.renderObject;
    final own = context.findRenderObject();
    if (height == null || box is! RenderBox || own is! RenderBox) return null;
    if (!box.hasSize || !own.hasSize) return null;
    final barBottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    final ownBottom = own.localToGlobal(Offset(0, own.size.height)).dy;
    // The padding this widget adds does not move its own bottom edge.
    return math.max(0.0, height - (barBottom - ownBottom));
  }

  void _measure() {
    if (!mounted || !_showing) return;
    final bar = _bar();
    if (bar == null) {
      // The bar is built a frame after it is shown.
      if (_tries++ < 5) {
        WidgetsBinding.instance
          ..addPostFrameCallback((_) => _measure())
          ..scheduleFrame();
      }
      return;
    }
    final overlap = _overlap(bar);
    if (overlap != null && (overlap - _inset).abs() > 0.5) {
      setState(() => _inset = overlap);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showing = _showing = SnackBarPresence.of(context);
    if (showing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    } else {
      _inset = 0;
      _tries = 0;
    }
    final used = showing ? _inset : 0.0;
    final data = MediaQuery.of(context);
    EdgeInsets less(EdgeInsets e) =>
        e.copyWith(bottom: math.max(0, e.bottom - used));
    return Padding(
      padding: EdgeInsets.only(bottom: used),
      // The room made for the snackbar already covers that much of the bottom
      // inset; a page (and its FAB, placed by the view padding) must not add
      // it again.
      child: MediaQuery(
        data: data.copyWith(
          padding: less(data.padding),
          viewPadding: less(data.viewPadding),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Margin that leaves the FAB's corner free of a snackbar (Android; iOS has no
/// FAB, so null). The root Scaffold shows snackbars, so a page's own FAB would
/// otherwise sit underneath one and could not be tapped while it shows.
EdgeInsetsGeometry? fabClearMargin(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform)
    ? null
    : const EdgeInsetsDirectional.fromSTEB(
        Space.lg,
        0,
        _fabClearance,
        Space.lg,
      );

/// Shows [message] as a plain confirmation snackbar that keeps the FAB free.
void showConfirmationSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), margin: fabClearMargin(context)),
    );
}

/// Shows [message] with an Undo action for 10 seconds and keeps [token] valid
/// for exactly as long: the token expires when the bar closes, when another
/// delete replaces it, or on navigation, and the bar closes when the token
/// expires. While a screen reader or switch access is on
/// (`accessibleNavigation`) no time runs out; turning it off starts the 10
/// seconds. A restore that fails shows its coded message with Undo again.
void showUndoSnackBar(
  BuildContext context,
  WidgetRef ref, {
  required String message,
  required UndoToken token,
}) {
  // Taken now: the row that asked for the delete is often gone by the time
  // Undo is pressed.
  final registry = ref.read(undoRegistryProvider);
  final errors = ref.read(errorLogProvider);
  final messenger = ScaffoldMessenger.of(context);
  final margin = fabClearMargin(context);
  registry.register(token);

  var shown = 0;
  void show(String text) {
    final mine = ++shown;
    messenger.hideCurrentSnackBar();
    final bar = _UndoBarState(messenger);
    final action = SnackBarAction(
      label: 'Undo',
      onPressed: () async {
        try {
          await token.undo();
        } on Object catch (error, stack) {
          final failure = recordFailure(errors, error, stack);
          if (!messenger.mounted) return;
          final said = '${failure.userMessage} (${failure.code})';
          // A refusal would be refused again; and nothing is offered once
          // navigation or a newer delete has ended this Undo.
          if (registry.current == token &&
              failure is! InvalidInputFailure &&
              failure is! NotFoundFailure) {
            show(said);
            return;
          }
          token.expire();
          messenger.showSnackBar(SnackBar(content: Text(said), margin: margin));
        }
      },
    );
    final controller = messenger.showSnackBar(
      SnackBar(
        content: _UndoContent(bar: bar, text: text, action: action),
        // Timed by [bar], which follows accessibleNavigation while it shows;
        // the messenger reads it only once.
        persist: true,
        margin: margin,
        padding: const EdgeInsetsDirectional.only(
          start: Space.lg,
          end: Space.sm,
        ),
      ),
    );
    token.onExpire(bar.end);
    controller.closed.then((_) {
      bar.close();
      // Not a bar that the retry has replaced: the retry's Undo is this token.
      if (mine == shown) token.expire();
    });
  }

  show(message);
}

/// What one Undo bar knows outside its widgets. A bar can be queued behind
/// another (no widget yet) or built by more than one Scaffold, so the time and
/// the ending live here.
///
/// Only the bar at the head of the messenger's queue is ever built, so a
/// mounted widget means `hideCurrentSnackBar` hides this bar and no other. A
/// queued one must never be closed from outside (that would hit the bar in
/// front): it is marked and leaves as soon as it is built.
class _UndoBarState {
  _UndoBarState(this.messenger);

  final ScaffoldMessengerState messenger;
  Timer? _timer;
  var _mounted = 0;
  var _ended = false;
  var _closed = false;

  /// The Undo is over: the bar must not stay.
  void end() {
    _ended = true;
    if (_mounted > 0) _hide();
  }

  void _hide() {
    if (!_closed && messenger.mounted) messenger.hideCurrentSnackBar();
  }

  void mount() {
    _mounted++;
    if (!_ended) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_closed || !messenger.mounted) return;
      _closed = true;
      messenger.removeCurrentSnackBar();
    });
  }

  void unmount() {
    if (--_mounted > 0) return;
    _timer?.cancel();
    _timer = null;
  }

  /// The bar has arrived, or the setting changed while it shows.
  void time({required bool stays}) {
    if (stays) {
      _timer?.cancel();
      _timer = null;
    } else if (!_closed) {
      _timer ??= Timer(undoSnackBarDuration, _hide);
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
  }
}

/// The message and Undo, laid out for the window and text size of now. Flutter's
/// own `action` slot sizes the button without the text scale, so it is not used.
class _UndoContent extends StatefulWidget {
  const _UndoContent({
    required this.bar,
    required this.text,
    required this.action,
  });

  final _UndoBarState bar;
  final String text;
  final Widget action;

  @override
  State<_UndoContent> createState() => _UndoContentState();
}

class _UndoContentState extends State<_UndoContent> {
  Animation<double>? _arrival;

  @override
  void initState() {
    super.initState();
    widget.bar.mount();
    _arrival = context.findAncestorWidgetOfExactType<SnackBar>()?.animation
      ?..addStatusListener(_time);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _time(_arrival?.status ?? AnimationStatus.completed);
  }

  void _time(AnimationStatus status) {
    if (!mounted || !status.isCompleted) return;
    widget.bar.time(stays: MediaQuery.accessibleNavigationOf(context));
  }

  @override
  void dispose() {
    _arrival?.removeStatusListener(_time);
    widget.bar.unmount();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read on every build so a change of the setting is heard of.
    MediaQuery.accessibleNavigationOf(context);
    if (widget.bar._ended && !widget.bar._closed) {
      // Gone before it arrived; [mount] takes the bar away.
      if (_arrival?.value == 0) return const SizedBox.shrink();
    }
    final size = MediaQuery.sizeOf(context);
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
    // Not on a short landscape window, which has no height for a second row.
    final stacked = large && size.width < 600 && size.width < size.height;
    final text = widget.text;
    final stop = text.endsWith('.') || text.endsWith(')') ? '' : '.';
    final words = ConstrainedBox(
      // A long message scrolls before the bar outgrows the window.
      constraints: BoxConstraints(maxHeight: size.height * 0.4),
      // The bar is a live region: this label is what a screen reader hears. A
      // scroll view would keep the words off it, and iOS reads only that.
      child: Semantics(
        label: '$text$stop Undo available.',
        child: ExcludeSemantics(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(text),
          ),
        ),
      ),
    );
    return Flex(
      direction: stacked ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      children: [
        if (stacked) words else Expanded(child: words),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          widthFactor: stacked ? null : 1,
          heightFactor: 1,
          child: widget.action,
        ),
      ],
    );
  }
}
