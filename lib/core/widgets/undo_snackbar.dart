import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// The app's [ScaffoldMessenger]: the stock one, plus whether a snackbar is
/// showing, so layouts can move out of its way ([SnackBarPresence]). Raw
/// `showSnackBar` calls count as well as the helpers below.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppMessengerState();
}

class _AppMessengerState extends ScaffoldMessengerState {
  /// A new list when the first is shown and at every close, so one snackbar
  /// taking another's place is heard of too.
  final _showing = ValueNotifier<List<Object>>(const []);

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
    // A queued one changes nothing on screen until the one before it closes.
    if (_showing.value.isEmpty) _showing.value = [..._live];
    controller.closed.then((_) {
      _live.remove(controller);
      if (mounted) _showing.value = [..._live];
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
  Widget build(BuildContext context) => _SnackWindow(
    // The whole window: a Scaffold takes the keyboard and the insets out of
    // what its snackbar can read.
    media: MediaQuery.of(context),
    child: SnackBarPresence(notifier: _showing, child: super.build(context)),
  );
}

class _SnackWindow extends InheritedWidget {
  const _SnackWindow({required this.media, required super.child});

  final MediaQueryData media;

  @override
  bool updateShouldNotify(_SnackWindow old) => media != old.media;
}

/// What the Scaffold that shows a snackbar keeps at its bottom. It goes above
/// that Scaffold, so the snackbar can tell how much height is left for it.
class SnackBarBase extends InheritedWidget {
  const SnackBarBase({
    super.key,
    this.bars = 0,
    this.addButton = false,
    required super.child,
  }) : _measured = null;

  const SnackBarBase._measured(_Height measured, {required super.child})
    : bars = 0,
      addButton = false,
      _measured = measured;

  /// The most its bottom bars take, the system's bottom inset not counted.
  final double bars;

  /// The height of a bottom bar as laid out, instead of [bars].
  final _Height? _measured;

  /// An add button floats above them, and a floating snackbar rests on it.
  final bool addButton;

  @override
  bool updateShouldNotify(SnackBarBase old) =>
      bars != old.bars ||
      addButton != old.addButton ||
      // A measured bar may have changed with this build: look again.
      _measured != null ||
      old._measured != null;
}

/// Holds a Scaffold's bottom [bar] to a height that leaves a snackbar room, and
/// tells the snackbar how tall it came out. A Scaffold lays its bottom bar out
/// before its snackbar, so the height is that of the same frame. A bar that
/// changes must change by a rebuild of this widget.
class SnackBarAboveBar extends StatefulWidget {
  const SnackBarAboveBar({super.key, required this.bar, required this.builder});

  final Widget bar;

  /// The Scaffold, given the bar to put at its bottom.
  final Widget Function(Widget bar) builder;

  @override
  State<SnackBarAboveBar> createState() => _SnackBarAboveBarState();
}

class _SnackBarAboveBarState extends State<SnackBarAboveBar> {
  final _height = _Height();

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final line = _lineHeight(context, scaler);
    return SnackBarBase._measured(
      _height,
      child: widget.builder(
        _MeasureHeight(
          _height,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                0,
                MediaQuery.sizeOf(context).height -
                    _barMargins -
                    _actionHeight(line),
              ),
            ),
            child: SingleChildScrollView(primary: false, child: widget.bar),
          ),
        ),
      ),
    );
  }
}

class _Height {
  double value = 0;
}

class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight(this.height, {required Widget super.child});

  final _Height height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(height);
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.height);

  final _Height height;

  @override
  void performLayout() {
    super.performLayout();
    height.value = size.height;
  }
}

/// A floating add button and the margin under it.
const _fabRoom = 56.0 + Space.lg;

/// A floating snackbar's margins (5 above, 10 below).
const _barMargins = 15.0;

/// One line of a snackbar's words (their style is `bodyMedium`) at the current
/// text size.
double _lineHeight(BuildContext context, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(style: Theme.of(context).textTheme.bodyMedium),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  );
  final height = painter.preferredLineHeight.ceilToDouble();
  painter.dispose();
  return height;
}

/// The height of a snackbar's action.
double _actionHeight(double line) =>
    math.max(Space.iosMinTarget + Space.xs, line);

/// Whether the action of a snackbar goes under the message rather than beside
/// it: large text on a narrow window, but not a short landscape one, which has
/// no height for a second row.
bool _stacks(MediaQueryData media) =>
    media.textScaler.scale(14) > 14 * 1.3 &&
    media.size.width < 600 &&
    media.size.width < media.size.height;

/// The height from the top of the window to what a floating snackbar rests on,
/// and whether the add button under it has to go. Worked out from what is
/// there now, so it is right on the very frame the window, the keyboard, the
/// text size or a bar changes. A bar taller than this is drawn off the screen.
({double height, bool dropAddButton}) _room(
  MediaQueryData media,
  double line,
  double bars,
  bool addButton,
) {
  // The keyboard covers the bars rather than adding to them.
  final base =
      media.size.height -
      math.max(media.viewInsets.bottom, media.viewPadding.bottom + bars);
  if (!addButton) return (height: base, dropAddButton: false);
  // The least any snackbar needs: one line, its action, and the margins.
  final least =
      _barMargins +
      (_stacks(media) ? line + _actionHeight(line) : _actionHeight(line));
  final drop = base - _fabRoom < least;
  return (height: drop ? base : base - _fabRoom, dropAddButton: drop);
}

/// Whether the add button of the Scaffold that [bars] belong to has to leave
/// while a snackbar shows: even the smallest would not fit above it.
bool snackBarDropsAddButton(BuildContext context, {required double bars}) {
  if (!SnackBarPresence.of(context)) return false;
  final media = _windowOf(context);
  final line = _lineHeight(context, media.textScaler);
  return _room(media, line, bars, true).dropAddButton;
}

/// The whole window's data. Outside the app's messenger there is only what is
/// around [context].
MediaQueryData _windowOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_SnackWindow>()?.media ??
    MediaQuery.of(context);

/// Whether a snackbar is showing under the app's [AppScaffoldMessenger].
/// Dependents are told again whenever one closes.
class SnackBarPresence extends InheritedNotifier<ValueNotifier<List<Object>>> {
  const SnackBarPresence({
    super.key,
    required ValueNotifier<List<Object>> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SnackBarPresence>()
          ?.notifier
          ?.value
          .isNotEmpty ??
      false;
}

/// Lays [child] (the page area of the shell) out above a showing snackbar by
/// the snackbar's own measured height, so the page ends where the bar begins:
/// nothing at the bottom of a page (Accept, a form's last button, a FAB) sits
/// under it, and what does not fit scrolls. Without a snackbar it adds nothing. The
/// floating bar sits at the bottom of the page area, so its height is the
/// overlap, whatever the text size, the width, the keyboard or the action.
class SnackBarReflow extends StatefulWidget {
  const SnackBarReflow({super.key, required this.child});

  final Widget child;

  /// Whether a showing snackbar leaves the page too short for an add button.
  static bool crowds(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Crowded>()?.crowded ?? false;

  @override
  State<SnackBarReflow> createState() => _SnackBarReflowState();
}

class _SnackBarReflowState extends State<SnackBarReflow> {
  double _inset = 0;
  double? _height;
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
    final height = (context.findRenderObject()! as RenderBox).size.height;
    if (overlap != null &&
        ((overlap - _inset).abs() > 0.5 || height != _height)) {
      setState(() {
        _inset = overlap;
        _height = height;
      });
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
    // Too little left for an add button under the Android app bar: it would
    // reach into the bar ([PageScaffold] leaves it out meanwhile).
    final crowded =
        used > 0 &&
        _height != null &&
        _height! - used < data.padding.top + kToolbarHeight + _fabRoom;
    // Where hardly anything is left, the bar covers the page rather than
    // squeeze it under its own top bar, which would overflow.
    return CustomSingleChildLayout(
      delegate: _AboveSnackBar(used, data.padding.top + kToolbarHeight),
      // The room made for the snackbar already covers that much of the bottom
      // inset; a page (and its FAB, placed by the view padding) must not add
      // it again.
      child: MediaQuery(
        data: data.copyWith(
          padding: less(data.padding),
          viewPadding: less(data.viewPadding),
        ),
        child: _Crowded(crowded: crowded, child: widget.child),
      ),
    );
  }
}

/// Gives the child the height above [inset], but never less than [least] while
/// there is that much.
class _AboveSnackBar extends SingleChildLayoutDelegate {
  const _AboveSnackBar(this.inset, this.least);

  final double inset;
  final double least;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final full = constraints.maxHeight;
    return BoxConstraints.tightFor(
      width: constraints.maxWidth,
      height: math.max(math.min(full, least), full - inset),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset.zero;

  @override
  bool shouldRelayout(_AboveSnackBar old) =>
      inset != old.inset || least != old.least;
}

class _Crowded extends InheritedWidget {
  const _Crowded({required this.crowded, required super.child});

  final bool crowded;

  @override
  bool updateShouldNotify(_Crowded old) => crowded != old.crowded;
}

/// The plain snackbar: every message the app shows is built here, so a long
/// one at large text or in a small window scrolls instead of growing the bar off
/// the screen.
SnackBar messageSnackBar(String message, {bool persist = false}) => SnackBar(
  content: _SnackContent(label: message, words: Text(message)),
  persist: persist,
  // No padding above and below: the content gives its own up when tight.
  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
);

/// A snackbar with an action inside its content: Flutter's own `action` slot
/// sizes the button without the text scale, and keeps it beside the message
/// however little that leaves the words.
SnackBar actionSnackBar({required Widget content, required bool persist}) =>
    SnackBar(
      content: content,
      persist: persist,
      padding: const EdgeInsetsDirectional.only(start: Space.lg, end: Space.sm),
    );

/// [message] with [action], laid out as the Undo bar is. [spoken] is what a
/// screen reader hears for the words.
Widget snackActionContent({
  required String spoken,
  required Widget message,
  required SnackBarAction action,
}) => _SnackContent(label: spoken, words: message, action: action);

/// The words of a snackbar, and its action if it has one, laid out for the
/// window, the bars and the text size of now. The words scroll when they do not
/// fit and are never given less than one line. The bar is a live region:
/// [label] is what a screen reader hears. A scroll view would keep the words
/// off it, and iOS reads only that.
class _SnackContent extends StatelessWidget {
  const _SnackContent({required this.label, required this.words, this.action});

  static const double _padding = 14;

  final String label;
  final Widget words;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final media = _windowOf(context);
    final base = context.dependOnInheritedWidgetOfExactType<SnackBarBase>();
    final measured = base?._measured;
    if (measured == null) {
      return _lay(context, media, base?.bars ?? 0, base?.addButton ?? false);
    }
    // Read while laying out, after the bar has been. The bar's own height
    // includes the inset it keeps clear of.
    return LayoutBuilder(
      builder: (context, _) => _lay(
        context,
        media,
        math.max(0, measured.value - media.viewPadding.bottom),
        false,
      ),
    );
  }

  Widget _lay(
    BuildContext context,
    MediaQueryData media,
    double bars,
    bool addButton,
  ) {
    final line = _lineHeight(context, media.textScaler);
    final room = _room(media, line, bars, addButton).height - _barMargins;
    final stacked = action != null && _stacks(media);
    // With an action, a long message also leaves most of the window alone.
    final most = action == null
        ? room
        : math.min(media.size.height * 0.4, room);
    final left = math.min(most, room - (stacked ? _actionHeight(line) : 0));
    final pad = ((left - line) / 2).clamp(0.0, _padding);
    final text = Padding(
      padding: EdgeInsets.symmetric(vertical: pad),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: math.max(line, left - 2 * pad)),
        child: Semantics(
          label: label,
          child: ExcludeSemantics(
            child: SingleChildScrollView(primary: false, child: words),
          ),
        ),
      ),
    );
    if (action == null) return text;
    return Flex(
      direction: stacked ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      children: [
        if (stacked) text else Expanded(child: text),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          widthFactor: stacked ? null : 1,
          heightFactor: 1,
          child: action,
        ),
      ],
    );
  }
}

/// Shows [message] as a plain confirmation snackbar, replacing any showing one.
void showConfirmationSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(messageSnackBar(message));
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
          messenger.showSnackBar(messageSnackBar(said));
        }
      },
    );
    final controller = messenger.showSnackBar(
      actionSnackBar(
        content: _UndoContent(bar: bar, text: text, action: action),
        // Timed by [bar], which follows accessibleNavigation while it shows;
        // the messenger reads it only once.
        persist: true,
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

/// The message and Undo, and the Undo bar's own life.
class _UndoContent extends StatefulWidget {
  const _UndoContent({
    required this.bar,
    required this.text,
    required this.action,
  });

  final _UndoBarState bar;
  final String text;
  final SnackBarAction action;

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
    final text = widget.text;
    final stop = text.endsWith('.') || text.endsWith(')') ? '' : '.';
    return snackActionContent(
      spoken: '$text$stop Undo available.',
      message: Text(text),
      action: widget.action,
    );
  }
}
