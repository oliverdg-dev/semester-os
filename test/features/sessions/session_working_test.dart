import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/sessions/domain/session_allows.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

final _t0 = DateTime.utc(2026, 10, 13, 8);
int _ms(DateTime d) => d.millisecondsSinceEpoch;

StudySession session(
  String id, {
  SessionStatus status = SessionStatus.planned,
  int startMinute = 0,
  int minutes = 50,
  int accumulated = 0,
  DateTime? startedAt,
  DateTime? segment,
  bool pinned = false,
  String task = 't1',
}) => StudySession(
  id: id,
  taskId: task,
  plannedStart: _t0.add(Duration(minutes: startMinute)),
  plannedEnd: _t0.add(Duration(minutes: startMinute + minutes)),
  status: status,
  isPinned: pinned,
  isAdHoc: false,
  startedAt: startedAt,
  endedAt: null,
  segmentStartedAt: segment,
  accumulatedSeconds: accumulated,
  actualMinutes: null,
  createdAt: _t0,
  updatedAt: _t0,
);

StudySession parked(String id, {int minutes = 50, String task = 't1'}) =>
    session(id, startedAt: _t0, accumulated: 600, minutes: minutes, task: task);

void main() {
  group('workingSession', () {
    final now = _ms(_t0.add(const Duration(minutes: 30)));

    test('nothing in progress is null', () {
      expect(workingSession([session('a')], now), isNull);
      expect(workingSession(const [], now), isNull);
    });

    test('active leads paused, paused leads a parked session past its end', () {
      final active = session('a', status: SessionStatus.active, segment: _t0);
      final paused = session('p', status: SessionStatus.paused, startedAt: _t0);
      final past = parked('k', minutes: 10);
      expect(workingSession([past, paused, active], now)!.id, 'a');
      expect(workingSession([past, paused], now)!.id, 'p');
      expect(workingSession([past], now)!.id, 'k');
    });

    test('a parked session is working only after its end (strictly)', () {
      final s = parked('k', minutes: 30);
      final end = _ms(s.plannedEnd);
      expect(workingSession([s], end), isNull, reason: 'at the end');
      expect(workingSession([s], end + 1)!.id, 'k', reason: '1 ms past');
    });

    test('a parked session of a finished task leads nothing', () {
      final s = parked('k', minutes: 10);
      expect(workingSession([s], now, openTaskIds: {'other'}), isNull);
      expect(workingSession([s], now, openTaskIds: {'t1'})!.id, 'k');
    });

    test('nextParkedPastEndUtcMs is the moment after the earliest end', () {
      final a = parked('a', minutes: 40);
      final b = parked('b', minutes: 20);
      expect(
        nextParkedPastEndUtcMs([a, b, session('plain')], _ms(_t0)),
        _ms(b.plannedEnd) + 1,
      );
      expect(nextParkedPastEndUtcMs([a, b], _ms(a.plannedEnd) + 5), isNull);
    });
  });

  group('planned time', () {
    final s = session(
      'a',
      status: SessionStatus.active,
      segment: _t0,
      startedAt: _t0,
      minutes: 50,
    );

    test(
      'not reached at 49:59, reached at exactly 50:00, over by whole seconds',
      () {
        expect(
          plannedTimeReached(
            s,
            _ms(_t0.add(const Duration(minutes: 49, seconds: 59))),
          ),
          isFalse,
        );
        expect(
          plannedTimeReached(s, _ms(_t0.add(const Duration(minutes: 50)))),
          isTrue,
        );
        expect(
          secondsOverPlanned(s, _ms(_t0.add(const Duration(minutes: 50)))),
          0,
        );
        expect(
          secondsOverPlanned(s, _ms(_t0.add(const Duration(minutes: 51)))),
          60,
        );
        expect(
          secondsOverPlanned(s, _ms(_t0.subtract(const Duration(hours: 1)))),
          0,
          reason: 'a clock moved back never goes negative',
        );
      },
    );

    test('a paused session counts the saved seconds only', () {
      final p = session(
        'p',
        status: SessionStatus.paused,
        accumulated: 50 * 60 + 5,
        startedAt: _t0,
      );
      expect(plannedTimeReached(p, _ms(_t0)), isTrue);
      expect(secondsOverPlanned(p, _ms(_t0.add(const Duration(days: 3)))), 5);
    });
  });

  group('SessionAllows', () {
    final now = _ms(_t0.add(const Duration(minutes: 10)));

    test('upcoming: start, pin, edit time, skip, remove', () {
      final a = SessionAllows.of(session('a', startMinute: 60), now);
      expect([
        a.start,
        a.pin,
        a.editTime,
        a.skip,
        a.remove,
      ], everyElement(isTrue));
      expect([a.pause, a.resume, a.complete], everyElement(isFalse));
    });

    test('missed: the same minus pin; the end minute itself is not missed', () {
      final s = session('a', minutes: 30);
      final end = _ms(s.plannedEnd);
      expect(SessionAllows.of(s, end).pin, isTrue);
      final missed = SessionAllows.of(s, end + 1);
      expect(missed.pin, isFalse);
      expect([
        missed.start,
        missed.editTime,
        missed.skip,
        missed.remove,
      ], everyElement(isTrue));
    });

    test('parked: resume, complete, skip; no edit, pin or remove', () {
      final a = SessionAllows.of(parked('k'), now);
      expect([a.start, a.complete, a.skip], everyElement(isTrue));
      expect([a.pin, a.editTime, a.remove, a.pause], everyElement(isFalse));
    });

    test('active and paused', () {
      final active = SessionAllows.of(
        session('a', status: SessionStatus.active, segment: _t0),
        now,
      );
      expect([
        active.pause,
        active.complete,
        active.skip,
      ], everyElement(isTrue));
      expect([
        active.resume,
        active.start,
        active.remove,
        active.editTime,
      ], everyElement(isFalse));
      final paused = SessionAllows.of(
        session('p', status: SessionStatus.paused, startedAt: _t0),
        now,
      );
      expect([
        paused.resume,
        paused.complete,
        paused.skip,
      ], everyElement(isTrue));
      expect([
        paused.pause,
        paused.start,
        paused.remove,
        paused.editTime,
      ], everyElement(isFalse));
    });

    test('finished sessions allow nothing', () {
      for (final status in [SessionStatus.completed, SessionStatus.skipped]) {
        expect(
          SessionAllows.of(session('x', status: status), now).isEmpty,
          isTrue,
          reason: status.name,
        );
      }
    });
  });
}
