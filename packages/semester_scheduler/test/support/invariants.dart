import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'format.dart';

const _ms = 60000;

/// A minute range in real time.
typedef _Range = ({int start, int end});

/// Asserts the rules every plan must obey, computed independently of the
/// engine's own stages (own availability expansion, own busy intervals, own
/// effort arithmetic). [label] names the case in failure messages.
///
/// Invariants (SCHEDULING_ALGORITHM §4-§6):
/// - proposed sessions are in order, whole minutes, never before the rounded
///   now, never overlapping each other and at least the break apart;
/// - each lies inside the enabled weekly windows and outside every exception;
/// - none overlaps (or sits within the break of) a pinned, ad-hoc, completed or
///   skipped session;
/// - none ends after its task's deadline unless the task is overdue;
/// - none belongs to a task that is not in the input;
/// - no task has more than `maxSessionsPerTaskPerDay` proposed sessions a day;
/// - a day's proposed minutes plus its existing pinned/ad-hoc/completed minutes
///   stay within the daily limit, unless nothing is proposed that day;
/// - a session is at least `min(minSessionMinutes, effort to schedule)` long;
/// - nothing is dropped silently: placed + unscheduled minutes of each task
///   equal its effort to schedule.
void expectValidPlan(
  SchedulerInput input,
  ScheduleResult result,
  String label,
) {
  final zone = input.zone;
  final breakMs = input.settings.breakMinutes * _ms;
  final config = input.config;
  final reason = label;
  final tasks = {for (final t in input.tasks) t.key: t};

  // Order, alignment, now.
  int? previousEnd;
  for (final s in result.sessions) {
    expect(s.startUtcMs % _ms, 0, reason: '$reason: minute aligned');
    expect(s.endUtcMs % _ms, 0, reason: '$reason: minute aligned');
    expect(s.endUtcMs, greaterThan(s.startUtcMs), reason: reason);
    expect(
      s.startUtcMs,
      greaterThanOrEqualTo(result.earliestStartUtcMs),
      reason: '$reason: before now ${fmt(s, zone)}',
    );
    expect(
      result.earliestStartUtcMs,
      greaterThanOrEqualTo(input.nowUtcMs),
      reason: reason,
    );
    if (previousEnd != null) {
      expect(
        s.startUtcMs - previousEnd,
        greaterThanOrEqualTo(breakMs),
        reason: '$reason: break before ${fmt(s, zone)}',
      );
    }
    previousEnd = s.endUtcMs;
  }

  // Availability and exceptions.
  final windows = <int, List<({int start, int end})>>{};
  for (final w in input.availability) {
    if (w.enabled && w.endMinute > w.startMinute) {
      (windows[w.dayOfWeek] ??= []).add((
        start: w.startMinute,
        end: w.endMinute,
      ));
    }
  }
  List<_Range> windowRanges(CivilDate d) {
    final out = <_Range>[];
    for (final w in windows[d.weekday] ?? const <({int start, int end})>[]) {
      out.add((
        start: _instant(zone, d, w.start),
        end: _instant(zone, d, w.end),
      ));
    }
    return out;
  }

  final exceptionRanges = <_Range>[
    for (final e in input.exceptions)
      (
        start: _instant(zone, e.date, e.startMinute),
        end: _instant(zone, e.date, e.endMinute),
      ),
  ];
  for (final s in result.sessions) {
    final d = zone.fromInstant(s.startUtcMs).date;
    final inside =
        windowRanges(d)
            .any((r) => r.start <= s.startUtcMs && s.endUtcMs <= r.end) ||
        _insideTouching(
          [
            ...windowRanges(d.addDays(-1)),
            ...windowRanges(d),
            ...windowRanges(d.addDays(1)),
          ],
          s.startUtcMs,
          s.endUtcMs,
        );
    expect(
      inside,
      isTrue,
      reason: '$reason: outside availability ${fmt(s, zone)}',
    );
    for (final r in exceptionRanges) {
      expect(
        s.startUtcMs < r.end && s.endUtcMs > r.start,
        isFalse,
        reason: '$reason: inside an exception ${fmt(s, zone)}',
      );
    }
  }

  // Existing busy sessions and daily totals.
  final blocks = <_Range>[];
  final fixedByDay = <CivilDate, int>{};
  void addFixed(int start, int end) {
    var cursor = start;
    while (cursor < end) {
      final d = zone.fromInstant(cursor).date;
      final midnight = _instant(zone, d, 1440);
      final stop = end < midnight ? end : midnight;
      fixedByDay[d] = (fixedByDay[d] ?? 0) + (stop - cursor) ~/ _ms;
      cursor = stop;
    }
  }

  // Studied minutes run on from the start, never past the block's last day.
  void addStudied(ExistingSession s, int minutes) {
    final start = s.startedAtUtcMs ?? s.plannedStartUtcMs;
    var end = start + (s.plannedEndUtcMs - s.plannedStartUtcMs);
    if (s.endedAtUtcMs != null && s.endedAtUtcMs! < end) end = s.endedAtUtcMs!;
    final run = start + minutes * _ms;
    final inside = run < end ? run : end;
    addFixed(start, inside > start ? inside : start);
    if (run > inside) {
      final d = zone.fromInstant(inside > start ? inside - 1 : start).date;
      fixedByDay[d] =
          (fixedByDay[d] ?? 0) +
          (run - (inside > start ? inside : start)) ~/ _ms;
    }
  }

  int studiedSeconds(ExistingSession s) {
    final segment = s.segmentStartedAtUtcMs;
    return s.accumulatedSeconds +
        (segment == null ? 0 : (input.nowUtcMs - segment) ~/ 1000);
  }

  bool covers(ExistingSession s) =>
      s.status == SessionStatus.active || s.plannedEndUtcMs > input.nowUtcMs;

  for (final s in input.sessions) {
    switch (s.status) {
      case SessionStatus.planned:
        final begun = s.startedAtUtcMs != null || s.accumulatedSeconds > 0;
        if (s.isPinned || s.isAdHoc) {
          blocks.add((start: s.plannedStartUtcMs, end: s.plannedEndUtcMs));
          if (!begun && s.plannedStartUtcMs >= input.nowUtcMs) {
            addFixed(s.plannedStartUtcMs, s.plannedEndUtcMs);
          }
        }
        if (begun) {
          final studied = s.accumulatedSeconds ~/ 60;
          addStudied(
            s,
            covers(s) && s.plannedMinutes > studied
                ? s.plannedMinutes
                : studied,
          );
        }
      case SessionStatus.completed:
      case SessionStatus.skipped:
        final real = s.startedAtUtcMs != null && s.endedAtUtcMs != null;
        final start = real ? s.startedAtUtcMs! : s.plannedStartUtcMs;
        final end = real ? s.endedAtUtcMs! : s.plannedEndUtcMs;
        blocks.add((start: start, end: end));
        if (s.status == SessionStatus.completed) {
          addFixed(start, end);
        } else {
          addStudied(s, s.studiedMinutes ?? 0);
        }
      case SessionStatus.active:
      case SessionStatus.paused:
        final studied = studiedSeconds(s) ~/ 60;
        if (!covers(s)) {
          blocks.add((start: s.plannedStartUtcMs, end: s.plannedEndUtcMs));
          addStudied(s, studied);
          break;
        }
        final left =
            s.plannedEndUtcMs - s.plannedStartUtcMs - studiedSeconds(s) * 1000;
        final reach = input.nowUtcMs + (left > 0 ? left : 0);
        blocks.add((
          start: input.nowUtcMs,
          end: s.plannedEndUtcMs > reach ? s.plannedEndUtcMs : reach,
        ));
        final today = zone.fromInstant(input.nowUtcMs).date;
        fixedByDay[today] =
            (fixedByDay[today] ?? 0) +
            (s.plannedMinutes > studied ? s.plannedMinutes : studied);
    }
  }
  for (final s in result.sessions) {
    for (final b in blocks) {
      if (b.end <= b.start) continue;
      expect(
        s.startUtcMs < b.end + breakMs && s.endUtcMs > b.start - breakMs,
        isFalse,
        reason: '$reason: ${fmt(s, zone)} too close to a busy interval',
      );
    }
  }

  // Deadlines and task keys.
  for (final s in result.sessions) {
    final t = tasks[s.taskKey];
    expect(t, isNotNull, reason: '$reason: unknown task ${s.taskKey}');
    final deadline = zone.toInstant(t!.deadline);
    if (deadline >= input.nowUtcMs) {
      expect(
        s.endUtcMs,
        lessThanOrEqualTo(deadline),
        reason: '$reason: after the deadline ${fmt(s, zone)}',
      );
    }
  }

  // Per-day limits and counts.
  final proposedByDay = <CivilDate, int>{};
  final perTaskDay = <String, int>{};
  for (final s in result.sessions) {
    final d = zone.fromInstant(s.startUtcMs).date;
    proposedByDay[d] =
        (proposedByDay[d] ?? 0) + (s.endUtcMs - s.startUtcMs) ~/ _ms;
    final key = '${s.taskKey}@$d';
    perTaskDay[key] = (perTaskDay[key] ?? 0) + 1;
  }
  proposedByDay.forEach((d, minutes) {
    expect(
      minutes + (fixedByDay[d] ?? 0),
      lessThanOrEqualTo(input.settings.dailyLimitMinutes),
      reason: '$reason: $d is over the daily limit',
    );
  });
  perTaskDay.forEach((k, n) {
    expect(
      n,
      lessThanOrEqualTo(config.maxSessionsPerTaskPerDay),
      reason: '$reason: $k',
    );
  });

  // Effort accounting and minimum length.
  final horizonStart = result.horizonStart;
  final horizonEnd = result.horizonEnd;
  for (final t in input.tasks) {
    var covered = 0;
    for (final s in input.sessions) {
      if (s.taskKey != t.key) continue;
      final live =
          s.status == SessionStatus.active || s.status == SessionStatus.paused;
      final setAside =
          s.status == SessionStatus.planned &&
          s.isPinned &&
          (s.startedAtUtcMs != null || s.accumulatedSeconds > 0);
      if (live || setAside) {
        final left = s.plannedMinutes - studiedSeconds(s) ~/ 60;
        if (covers(s) && left > 0) covered += left;
        continue;
      }
      if (s.status != SessionStatus.planned) continue;
      if (s.plannedStartUtcMs < input.nowUtcMs) continue;
      final d = zone.fromInstant(s.plannedStartUtcMs).date;
      final outside = d.isBefore(horizonStart) || d.isAfter(horizonEnd);
      if (s.isPinned || outside) covered += s.plannedMinutes;
    }
    final effort = (t.remainingEffortMinutes - covered).clamp(0, 1 << 30);
    final placed = placedMinutes(result, t.key);
    final left = unscheduledMinutes(result, t.key);
    expect(
      placed + left,
      effort,
      reason: '$reason: ${t.key} placed $placed + unscheduled $left',
    );
    final minLen = effort < config.minSessionMinutes
        ? effort
        : config.minSessionMinutes;
    for (final s in result.sessions.where((s) => s.taskKey == t.key)) {
      expect(
        minutesOf(s),
        greaterThanOrEqualTo(minLen),
        reason: '$reason: too short ${fmt(s, zone)}',
      );
    }
  }
}

int _instant(ZoneConverter zone, CivilDate d, int minute) => minute >= 1440
    ? zone.toInstant(CivilDateTime(d.addDays(1), minute - 1440))
    : zone.toInstant(CivilDateTime(d, minute));

/// Whether `[start, end]` is covered by [ranges] (touching ranges chain).
bool _insideTouching(List<_Range> ranges, int start, int end) {
  final sorted = ranges.where((r) => r.end > r.start).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  var covered = start;
  for (final r in sorted) {
    if (r.start > covered) break;
    if (r.end > covered) covered = r.end;
    if (covered >= end) return true;
  }
  return false;
}
