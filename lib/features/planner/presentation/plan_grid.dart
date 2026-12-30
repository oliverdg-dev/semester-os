import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/session_day.dart';
import '../../sessions/domain/study_session.dart';
import '../../sessions/presentation/session_status.dart';
import '../../tasks/domain/task.dart';
import '../domain/plan_days.dart';
import 'plan_copy.dart';

/// Height of one hour in the grid. A 45 minute block is exactly a 48 dp tap
/// target; shorter sessions are drawn that tall ([_minVisibleMinutes]).
const _hourHeight = 64.0;
const _minVisibleMinutes = 45;
const _axisWidth = 48.0;

/// The narrowest a lane may be: a tap target. A week that needs more room
/// than the window has (many overlaps) scrolls sideways instead of shrinking.
const _minLaneWidth = Space.minTarget;

/// A time grid of [days] (3 or 7 columns): hours down the side, one column
/// per day, a block per session part. Sessions that overlap sit side by side
/// and the column grows with them, so no block is narrower than a lane of a
/// day without overlaps. A block opens the session's detail; nothing drags
/// (RESPONSIVE_DESIGN §2).
///
/// A block's top is the wall-clock minute its part starts at, so columns line
/// up; its height is the real time of the part, so a DST day (23 or 25 hours)
/// keeps true lengths. A part that crosses midnight is drawn on both days.
///
/// It is a sliver: the day headers (and [pinnedBar], when given) stay pinned
/// while the hours scroll under them, in the page's one vertical scroll.
///
/// When [reveal] is pending and today is in view with a session running or
/// still ahead, the page scrolls just far enough to show that block between the
/// pinned part and the system's bottom inset; otherwise it does not scroll. A
/// parked session is neither: its block sits where it was started, not where
/// it will happen.
class PlanTimeGrid extends StatefulWidget {
  const PlanTimeGrid({
    super.key,
    required this.days,
    required this.sessions,
    required this.tasks,
    required this.zone,
    required this.today,
    required this.nowUtcMs,
    required this.dailyLimitMinutes,
    required this.reveal,
    this.pinnedBar,
    this.tray,
    this.trayWidth = 0,
  });

  final PlanReveal reveal;

  /// The week range bar, where the window is tall enough to keep it in place.
  final Widget? pinnedBar;

  /// The column beside the grid.
  final Widget? tray;
  final double trayWidth;

  final List<CivilDate> days;
  final List<StudySession> sessions;
  final Map<String, TaskListItem> tasks;
  final ZoneConverter zone;
  final CivilDate today;
  final int nowUtcMs;
  final int dailyLimitMinutes;

  @override
  State<PlanTimeGrid> createState() => _PlanTimeGridState();
}

class _PlanTimeGridState extends State<PlanTimeGrid> {
  /// The block to open on.
  final _next = GlobalKey();
  final _pinned = GlobalKey();

  /// The day headers follow the hours sideways.
  final _sideways = ScrollController();
  final _headerSideways = ScrollController();

  @override
  void initState() {
    super.initState();
    _sideways.addListener(() {
      if (_headerSideways.hasClients) _headerSideways.jumpTo(_sideways.offset);
    });
  }

  @override
  void dispose() {
    _sideways.dispose();
    _headerSideways.dispose();
    super.dispose();
  }

  double _pinnedExtent() => _pinned.currentContext?.size?.height ?? 0;

  /// The page runs under the system's bottom inset (gesture bar, home
  /// indicator, iOS tab bar); read above the body's safe area, which drops it.
  double _bottomInset() =>
      MediaQuery.paddingOf(Scaffold.of(context).context).bottom;

  /// After layout; the request is one-shot, so a tick, a write or a new layout
  /// of the same range never scrolls.
  void _revealNext() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !widget.reveal.pending) return;
    widget.reveal.pending = false;
    _next.currentContext?.findRenderObject()?.showOnScreen();
  });

  /// Today's first session that is running, paused or has not ended.
  StudySession? _upcoming(List<LanedSlice> today) {
    for (final l in today) {
      final s = l.slice.session;
      final done =
          s.status == SessionStatus.completed ||
          s.status == SessionStatus.skipped;
      if (!done &&
          !s.isParked &&
          (s.isLive ||
              sessionSpan(s).end.millisecondsSinceEpoch > widget.nowUtcMs)) {
        return s;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final PlanTimeGrid(
      :days,
      :sessions,
      :tasks,
      :zone,
      :today,
      :nowUtcMs,
      :dailyLimitMinutes,
      :reveal,
      :pinnedBar,
      :tray,
      :trayWidth,
    ) = widget;
    if (reveal.pending) _revealNext();
    final perDay = [
      for (final d in days)
        assignLanes(
          daySlices(sessions, d, zone),
          minVisibleMinutes: _minVisibleMinutes,
        ),
    ];
    final range = gridHourRange([
      for (final day in perDay)
        for (final l in day) l.slice,
    ], minVisibleMinutes: _minVisibleMinutes);
    // A block drawn past 24:00 (a late short one) gets the room below it, so it
    // keeps its tap height at its own time.
    var lastMinute = range.endHour * 60;
    for (final day in perDay) {
      for (final l in day) {
        lastMinute = math.max(
          lastMinute,
          l.slice.startMinute + _minVisibleMinutes,
        );
      }
    }
    final height = (lastMinute - range.startHour * 60) * _hourHeight / 60;
    final flex = [for (final day in perDay) maxLanes(day)];
    final todayAt = days.indexOf(today);
    final upcoming = todayAt < 0 ? null : _upcoming(perDay[todayAt]);
    final empty = perDay.every((d) => d.isEmpty);
    final lanes = flex.fold(0, (a, b) => a + b);
    final needed = _axisWidth + lanes * _minLaneWidth;
    Widget sideways(ScrollController controller, Widget child) => LayoutBuilder(
      builder: (context, box) {
        if (needed <= box.maxWidth) return child;
        return SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          // The headers only follow; the hours are what is dragged.
          physics: controller == _headerSideways
              ? const NeverScrollableScrollPhysics()
              : null,
          child: SizedBox(width: needed, child: child),
        );
      },
    );
    Widget beside(Widget grid, Widget? side) => tray == null
        ? grid
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: grid),
              const SizedBox(width: Space.lg),
              SizedBox(width: trayWidth, child: side),
            ],
          );

    final headers = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: _axisWidth),
        for (var i = 0; i < days.length; i++)
          Expanded(
            flex: flex[i],
            child: _DayHeader(
              date: days[i],
              isToday: days[i] == today,
              minutes: dayLoadMinutes(
                sessions,
                days[i],
                zone,
                nowUtcMs: nowUtcMs,
              ),
              dailyLimitMinutes: dailyLimitMinutes,
            ),
          ),
      ],
    );
    final hours = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (empty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.md),
            child: Text(
              PlanCopy.nothingPlannedRange,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HourAxis(startHour: range.startHour, endHour: range.endHour),
              for (var i = 0; i < days.length; i++)
                Expanded(
                  flex: flex[i],
                  child: _DayColumn(
                    startHour: range.startHour,
                    highlight: days[i] == today,
                    slices: perDay[i],
                    tasks: tasks,
                    zone: zone,
                    nowUtcMs: nowUtcMs,
                    upcoming: days[i] == today ? upcoming : null,
                    upcomingKey: _next,
                    pinnedExtent: _pinnedExtent,
                    bottomInset: _bottomInset,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    // The pinned days stay put while the hours move, so one reading order
    // across both changes with the scroll and Tab skips blocks: days (and the
    // bar) first, then the hours, each read on its own.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: SliverMainAxisGroup(
        slivers: [
          PinnedHeaderSliver(
            child: _inTurn(
              1,
              ColoredBox(
                key: _pinned,
                color: theme.scaffoldBackgroundColor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?pinnedBar,
                    Padding(
                      padding: const EdgeInsets.only(top: Space.md),
                      child: beside(sideways(_headerSideways, headers), null),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: _inTurn(
              2,
              beside(
                FocusTraversalGroup(child: sideways(_sideways, hours)),
                tray,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _inTurn(int order, Widget child) => FocusTraversalOrder(
    order: NumericFocusOrder(order.toDouble()),
    child: FocusTraversalGroup(child: child),
  );
}

/// A request to bring today's next session into view, made once per range the
/// student chooses and used up by the grid.
class PlanReveal {
  bool pending = false;
}

/// Keeps a block clear of the pinned part and the bottom inset when something asks to see it: the
/// opening scroll, keyboard focus, a screen reader. The viewport already puts a
/// block it went past below the pinned part, but in a sliver group it also
/// takes that height off the other direction, stopping short by it: asking for
/// that much more below the block makes up the difference.
class _RevealWhole extends SingleChildRenderObjectWidget {
  const _RevealWhole({
    required this.pinnedExtent,
    required this.bottomInset,
    super.child,
  });

  final double Function() pinnedExtent;
  final double Function() bottomInset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRevealWhole(pinnedExtent, bottomInset);

  @override
  void updateRenderObject(BuildContext context, _RenderRevealWhole object) =>
      object
        ..pinnedExtent = pinnedExtent
        ..bottomInset = bottomInset;
}

class _RenderRevealWhole extends RenderProxyBox {
  _RenderRevealWhole(this.pinnedExtent, this.bottomInset);

  double Function() pinnedExtent;
  double Function() bottomInset;

  /// The height the page has under its pinned parts.
  double _room() {
    var node = parent;
    while (node != null &&
        !(node is RenderViewportBase && node.axis == Axis.vertical)) {
      node = node.parent;
    }
    if (node is! RenderViewportBase) return double.infinity;
    return node.size.height - node.getOffsetToReveal(this, 0).rect.top;
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    final target = descendant == null
        ? rect ?? paintBounds
        : MatrixUtils.transformRect(
            descendant.getTransformTo(this),
            rect ?? descendant.paintBounds,
          );
    final inset = bottomInset();
    super.showOnScreen(
      rect: Rect.fromLTRB(
        target.left,
        target.top,
        target.right,
        // No taller than the room, or a long block would show its end with
        // its title above the pinned days.
        math.min(target.bottom, target.top + _room() - inset) +
            pinnedExtent() +
            inset,
      ),
      duration: duration,
      curve: curve,
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.date,
    required this.isToday,
    required this.minutes,
    required this.dailyLimitMinutes,
  });

  final CivilDate date;
  final bool isToday;
  final int minutes;
  final int dailyLimitMinutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weekday = DateFormat.E().format(
      DateTime(date.year, date.month, date.day),
    );
    final over = isOverDailyLimit(minutes, dailyLimitMinutes);
    // A narrow column shrinks the line instead of wrapping it.
    Widget line(String text, Color color) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: context.appText.numericSmall.copyWith(color: color),
      ),
    );
    return Semantics(
      header: true,
      container: true,
      excludeSemantics: true,
      label: [
        if (isToday) PlanCopy.todayMarker,
        formatCivilDate(date),
        if (minutes > 0)
          spokenDurations(PlanCopy.load(minutes, dailyLimitMinutes)),
      ].join(', '),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Column(
          children: [
            Text(
              weekday,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: isToday ? FontWeight.w700 : null,
              ),
            ),
            Text(
              '${date.day}',
              style: context.appText.numeric.copyWith(
                fontWeight: isToday ? FontWeight.w700 : null,
              ),
            ),
            if (isToday)
              Text(
                PlanCopy.todayMarker,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            if (minutes > 0)
              line(
                formatMinutes(minutes),
                over
                    ? context.semantic.capacity
                    : theme.colorScheme.onSurfaceVariant,
              ),
            // Words, not only colour.
            if (over) line(PlanCopy.overLimitShort, context.semantic.capacity),
          ],
        ),
      ),
    );
  }
}

class _HourAxis extends StatelessWidget {
  const _HourAxis({required this.startHour, required this.endHour});

  final int startHour;
  final int endHour;

  @override
  Widget build(BuildContext context) {
    final style = context.appText.numericSmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: _axisWidth,
        child: Stack(
          children: [
            for (var h = startHour; h < endHour; h++)
              Positioned(
                top: (h - startHour) * _hourHeight,
                left: 0,
                right: Space.xs,
                child: Text(
                  formatMinuteOfDay(h * 60),
                  textAlign: TextAlign.end,
                  style: style,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.startHour,
    required this.highlight,
    required this.slices,
    required this.tasks,
    required this.zone,
    required this.nowUtcMs,
    required this.upcoming,
    required this.upcomingKey,
    required this.pinnedExtent,
    required this.bottomInset,
  });

  final double Function() pinnedExtent;
  final double Function() bottomInset;
  final StudySession? upcoming;
  final GlobalKey upcomingKey;
  final int startHour;
  final bool highlight;
  final List<LanedSlice> slices;
  final Map<String, TaskListItem> tasks;
  final ZoneConverter zone;
  final int nowUtcMs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlight ? scheme.surfaceContainerHighest : null,
        border: BorderDirectional(
          start: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: CustomPaint(
        painter: _HourLines(color: scheme.outlineVariant),
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              for (final l in slices)
                () {
                  final top =
                      (l.slice.startMinute - startHour * 60) * _hourHeight / 60;
                  final h = math.min(
                    math.max(l.slice.minutes, _minVisibleMinutes) *
                        _hourHeight /
                        60,
                    box.maxHeight - top,
                  );
                  final w = box.maxWidth / l.lanes;
                  return Positioned(
                    top: top,
                    left: l.lane * w,
                    width: w,
                    height: h,
                    child: KeyedSubtree(
                      key: identical(l.slice.session, upcoming)
                          ? upcomingKey
                          : null,
                      child: _RevealWhole(
                        pinnedExtent: pinnedExtent,
                        bottomInset: bottomInset,
                        child: _Block(
                          slice: l.slice,
                          item: tasks[l.slice.session.taskId],
                          zone: zone,
                          nowUtcMs: nowUtcMs,
                        ),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ),
      ),
    );
  }
}

class _HourLines extends CustomPainter {
  const _HourLines({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.5;
    for (var y = 0.0; y < size.height; y += _hourHeight) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_HourLines old) => old.color != color;
}

/// Below this width a block is narrow (a column of the 7-day grid): smaller
/// type, no end time.
const _narrowBlock = 96.0;

/// One session part. The subject colour is its outline and, while it is only
/// planned, a faint wash; the subject's name says the same in words where the
/// block has room, and the status icon and pin are shapes, so nothing rests on
/// colour alone.
///
/// A block that runs short of room drops, in this order: the subject name, the
/// title's lines after the first, the start time (a narrow pinned block). The
/// status icon, the pin and one line of the title always stay. The screen
/// reader label carries everything whatever is drawn.
class _Block extends StatelessWidget {
  const _Block({
    required this.slice,
    required this.item,
    required this.zone,
    required this.nowUtcMs,
  });

  final DaySlice slice;
  final TaskListItem? item;
  final ZoneConverter zone;
  final int nowUtcMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ios = isCupertinoPlatform(theme.platform);
    final s = slice.session;
    final status = sessionStatusLabel(s, nowUtcMs);
    final span = sessionSpan(s);
    final start = zone.fromInstant(span.start.millisecondsSinceEpoch);
    final end = zone.fromInstant(span.end.millisecondsSinceEpoch);
    final title = item?.task.title ?? PlanCopy.unknownTask;
    final subject = item?.subject;
    final colors = context.semantic.subjects;
    final color = subject == null
        ? scheme.outline
        : colors[subject.colorIndex.clamp(0, colors.length - 1)];
    final fill = switch (status) {
      'Active' || 'Paused' => scheme.primaryContainer,
      'Missed' => context.semantic.attentionContainer,
      'Completed' || 'Skipped' => scheme.surface,
      _ => Color.alphaBlend(
        color.withValues(
          alpha: theme.brightness == Brightness.light ? 0.1 : 0.18,
        ),
        scheme.surface,
      ),
    };
    void open() => Routes.openSession(context, s.id);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: PlanCopy.sessionLabel(
        title: title,
        start: start,
        end: end,
        status: status,
        subject: subject?.name,
        isPinned: s.isPinned,
      ),
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.all(Space.hairline),
        child: Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radii.chip),
            side: BorderSide(color: color, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            // Keyboard focus must not leave the block under the pinned part.
            onFocusChange: (focused) {
              if (!focused) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) context.findRenderObject()?.showOnScreen();
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.xs,
                vertical: Space.xxs,
              ),
              child: LayoutBuilder(
                builder: (context, box) => ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.topStart,
                    maxHeight: double.infinity,
                    child: _content(
                      context,
                      box.maxWidth,
                      box.maxHeight,
                      title: title,
                      subject: subject?.name,
                      icon: sessionStatusIcon(ios: ios, status: status),
                      pin: !s.isPinned
                          ? null
                          : ios
                          ? CupertinoIcons.pin_fill
                          : Icons.push_pin,
                      endMinute: slice.continuesToNext ? 1440 : end.minuteOfDay,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    double width,
    double height, {
    required String title,
    required String? subject,
    required IconData icon,
    required IconData? pin,
    required int endMinute,
  }) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final scaler = MediaQuery.textScalerOf(context);
    final narrow = width < _narrowBlock;
    final titleStyle =
        (narrow ? theme.textTheme.labelMedium : theme.textTheme.bodySmall)!
            .copyWith(color: ink);
    final subjectStyle = theme.textTheme.labelSmall!;
    // The time is the title's size, never louder than it.
    final timeStyle = context.appText.numericSmall.copyWith(
      fontSize: titleStyle.fontSize,
      height: titleStyle.height,
    );
    double lineOf(TextStyle style) =>
        scaler.scale(style.fontSize!) * (style.height ?? 1.2);
    final titleLine = lineOf(titleStyle);
    final subjectLine = lineOf(subjectStyle);
    final room = math.max(0.0, height - lineOf(timeStyle));

    // The title takes up to two lines first, then the subject, then the title
    // takes what is left.
    final fits = math.max(1, (room / titleLine).floor());
    final painter = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: math.max(0, width));
    final wanted = painter.computeLineMetrics().length;
    painter.dispose();
    final first = math.min(math.min(wanted, 2), fits);
    final showSubject =
        subject != null && room - first * titleLine >= subjectLine;
    final titleLines = math.max(
      1,
      ((room - (showSubject ? subjectLine : 0)) / titleLine).floor(),
    );

    // Icon (14), gap, pin (12): what is left may hold the time.
    final showTime = width - (pin == null ? 16 : 30) >= 24;
    final time = !showTime
        ? null
        : narrow
        ? formatMinuteOfDay(slice.startMinute)
        : formatMinuteRange(slice.startMinute, endMinute);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (width >= 14) Icon(icon, size: 14, color: ink),
              if (pin != null && width >= 28) ...[
                const SizedBox(width: Space.xxs),
                Icon(pin, size: 12, color: ink),
              ],
              if (time != null) ...[
                const SizedBox(width: Space.xxs),
                Flexible(
                  // A narrow block shrinks the clock instead of wrapping it.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(time, style: timeStyle),
                  ),
                ),
              ],
            ],
          ),
          Text(
            title,
            maxLines: titleLines,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
          if (showSubject)
            Text(
              subject,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: subjectStyle,
            ),
        ],
      ),
    );
  }
}
