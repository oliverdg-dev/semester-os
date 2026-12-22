import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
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
class PlanTimeGrid extends StatelessWidget {
  const PlanTimeGrid({
    super.key,
    required this.days,
    required this.sessions,
    required this.tasks,
    required this.zone,
    required this.today,
    required this.nowUtcMs,
    required this.dailyLimitMinutes,
  });

  final List<CivilDate> days;
  final List<StudySession> sessions;
  final Map<String, TaskListItem> tasks;
  final ZoneConverter zone;
  final CivilDate today;
  final int nowUtcMs;
  final int dailyLimitMinutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    final empty = perDay.every((d) => d.isEmpty);
    final lanes = flex.fold(0, (a, b) => a + b);
    final needed = _axisWidth + lanes * _minLaneWidth;
    return LayoutBuilder(
      builder: (context, box) {
        final scrolls = needed > box.maxWidth;
        final grid = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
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
            ),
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
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
        if (!scrolls) return grid;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: needed, child: grid),
        );
      },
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
        if (minutes > 0) PlanCopy.load(minutes, dailyLimitMinutes),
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
  });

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
                    child: _Block(
                      slice: l.slice,
                      item: tasks[l.slice.session.taskId],
                      zone: zone,
                      nowUtcMs: nowUtcMs,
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
    final fill = switch (status) {
      'Active' || 'Paused' => scheme.primaryContainer,
      'Missed' => context.semantic.attentionContainer,
      'Completed' || 'Skipped' => scheme.surface,
      _ => scheme.surfaceContainerHigh,
    };
    final subject = item?.subject;
    final stripe = subject == null
        ? scheme.outline
        : context.semantic.subjects[subject.colorIndex.clamp(
            0,
            context.semantic.subjects.length - 1,
          )];
    // Clock of the part as drawn: a part that continues past midnight ends at
    // 24:00, one that continues from yesterday starts at 00:00.
    final partStart = formatMinuteOfDay(slice.startMinute);
    final partEnd = slice.continuesToNext ? 1440 : end.minuteOfDay;
    final partRange = formatMinuteRange(slice.startMinute, partEnd);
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
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: Space.xs,
                  child: ColoredBox(color: stripe),
                ),
                Expanded(
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: AlignmentDirectional.topStart,
                      maxHeight: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.all(Space.xs),
                        child: LayoutBuilder(
                          builder: (context, box) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (box.maxWidth >= 28) ...[
                                    Icon(
                                      sessionStatusIcon(
                                        ios: ios,
                                        status: status,
                                      ),
                                      size: 14,
                                      color: scheme.onSurface,
                                    ),
                                    const SizedBox(width: Space.xxs),
                                  ],
                                  Flexible(
                                    // A narrow block shrinks the clock to fit
                                    // instead of wrapping "06:" over "00".
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: Text(
                                        box.maxWidth > 96
                                            ? partRange
                                            : partStart,
                                        style: context.appText.numericSmall,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              // One line, cut with an ellipsis: a narrow column
                              // would otherwise break a word in two.
                              Text(
                                title,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
