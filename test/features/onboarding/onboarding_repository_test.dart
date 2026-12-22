import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/onboarding/data/onboarding_repository.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../support/plan_harness.dart';

/// Fails the [failAt]th window insert, like a disk that fills up half way.
class _HalfWayAvailability extends AvailabilityRepository {
  _HalfWayAvailability(super.db, {required super.clock});

  static const failAt = 3;
  int inserts = 0;

  @override
  Future<StudyWindow> insertWindowInTransaction(StudyWindowInput input) {
    if (++inserts == failAt) throw const DatabaseWriteFailure();
    return super.insertWindowInTransaction(input);
  }
}

void main() {
  late PlanHarness h;
  late OnboardingRepository repo;

  setUp(() {
    h = PlanHarness(now: '2026-10-12 01:00');
    repo = OnboardingRepository(
      h.db,
      clock: h.clock,
      availability: h.availability,
    );
  });

  Future<List<(int, int, int)>> rows() async => [
    for (final w in await h.availability.windows())
      (w.dayOfWeek, w.startMinute, w.endMinute),
  ];

  Future<int> allWindowRows() async =>
      (await h.db
              .customSelect('SELECT COUNT(*) AS n FROM availability')
              .getSingle())
          .read<int>('n');

  group('the first-run decision', () {
    test('an empty install needs onboarding', () async {
      expect(await repo.mark(), OnboardingMark.notStarted);
      expect(await repo.hasData(), isFalse);
      expect(await repo.needed(), isTrue);
    });

    Future<void> only(String what, Future<void> Function() seed) async {
      await seed();
      expect(await repo.hasData(), isTrue, reason: what);
      expect(await repo.needed(), isFalse, reason: what);
    }

    test('a study time alone', () async {
      await only('study time', () => h.addDailyWindow(1080, 1260));
    });
    test('a task alone', () async {
      await only('task', () async => h.addTask('Essay'));
    });
    test('a subject alone', () async {
      await only(
        'subject',
        () async =>
            h.subjects.create(const SubjectInput(name: 'Maths', colorIndex: 0)),
      );
    });
    test('a busy time alone', () async {
      await only(
        'busy time',
        () async => h.db.customStatement(
          'INSERT INTO availability_exceptions (id, date, start_minute, '
          'end_minute, created_at, updated_at) VALUES '
          "('b', '2026-10-14', 600, 660, 1, 1)",
        ),
      );
    });
    test('a deleted task still counts: the student is not new', () async {
      await only('deleted task', () async {
        final t = await h.addTask('Essay');
        await h.tasks.delete(t.id);
      });
    });
    test('a deleted study time still counts', () async {
      await only('deleted window', () async {
        final w = await h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: 1,
            startMinute: 600,
            endMinute: 720,
          ),
        );
        await h.availability.deleteWindow(w.id);
      });
    });

    test('a started mark needs onboarding even though onboarding wrote '
        'study times', () async {
      await repo.begin();
      await repo.applyPresets({StudyPreset.weekends});
      expect(await repo.hasData(), isTrue);
      expect(await repo.needed(), isTrue);
    });

    test('a missing settings row never traps the student', () async {
      await h.db.customStatement('DELETE FROM settings');
      expect(await repo.mark(), OnboardingMark.done);
      expect(await repo.needed(), isFalse);
    });
  });

  group('begin', () {
    test('records the start once and never goes back', () async {
      await repo.begin();
      expect(await repo.mark(), OnboardingMark.started);
      await repo.begin();
      expect(await repo.mark(), OnboardingMark.started);
      await repo.skip();
      await repo.begin();
      expect(await repo.mark(), OnboardingMark.skipped);
    });

    test('is refused without a settings row', () async {
      await h.db.customStatement('DELETE FROM settings');
      await expectLater(repo.begin(), throwsA(isA<NotFoundFailure>()));
    });
  });

  group('applyPresets', () {
    test('each preset writes exactly its windows', () async {
      await repo.applyPresets({StudyPreset.weekdayEvenings});
      expect(await rows(), [for (var d = 1; d <= 5; d++) (d, 1080, 1260)]);
    });

    test('Weekends: Saturday and Sunday 10:00-16:00 only', () async {
      await repo.applyPresets({StudyPreset.weekends});
      expect(await rows(), [(6, 600, 960), (7, 600, 960)]);
    });

    test('both add up to seven days', () async {
      await repo.applyPresets(StudyPreset.values.toSet());
      expect((await rows()).map((r) => r.$1), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('the same preset twice writes nothing new', () async {
      await repo.applyPresets({StudyPreset.weekdayEvenings});
      final ids = [for (final w in await h.availability.windows()) w.id];
      await repo.applyPresets({StudyPreset.weekdayEvenings});
      expect([for (final w in await h.availability.windows()) w.id], ids);
      expect(await allWindowRows(), 5);
    });

    test('a preset replaces the times on its days only', () async {
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 360, endMinute: 480),
      );
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 6, startMinute: 360, endMinute: 480),
      );
      await repo.applyPresets({StudyPreset.weekdayEvenings});
      final r = await rows();
      expect(r.where((x) => x.$1 == 1), [(1, 1080, 1260)]);
      expect(r.where((x) => x.$1 == 6), [(6, 360, 480)], reason: 'untouched');
    });

    test('no preset writes nothing', () async {
      await repo.applyPresets({});
      expect(await allWindowRows(), 0);
    });

    test('a failure half way leaves no rows and no mark', () async {
      final half = _HalfWayAvailability(h.db, clock: h.clock);
      final r = OnboardingRepository(h.db, clock: h.clock, availability: half);
      await expectLater(
        r.applyPresets({StudyPreset.weekdayEvenings}),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await allWindowRows(), 0, reason: 'rolled back');
    });
  });

  group('setDays (the editor\'s rules)', () {
    test(
      'refuses overlapping ranges, short ranges and more than 6 a day',
      () async {
        MinuteRange r(int s, int e) => (startMinute: s, endMinute: e);
        await expectLater(
          h.availability.setDays({
            1: [r(600, 720), r(700, 800)],
          }),
          throwsA(isA<InvalidInputFailure>()),
          reason: 'overlap',
        );
        await expectLater(
          h.availability.setDays({
            1: [r(600, 614)],
          }),
          throwsA(isA<InvalidInputFailure>()),
          reason: '14 minutes',
        );
        await expectLater(
          h.availability.setDays({
            1: [for (var i = 0; i < 7; i++) r(i * 120, i * 120 + 60)],
          }),
          throwsA(isA<InvalidInputFailure>()),
          reason: 'seven times',
        );
        await expectLater(
          h.availability.setDays({
            8: [r(600, 720)],
          }),
          throwsA(isA<InvalidInputFailure>()),
          reason: 'day 8',
        );
        expect(await allWindowRows(), 0, reason: 'nothing written');
      },
    );

    test(
      'exactly the minimum length (15) and the most (6) are accepted',
      () async {
        MinuteRange r(int s, int e) => (startMinute: s, endMinute: e);
        expect(
          await h.availability.setDays({
            1: [r(600, 615)],
            2: [for (var i = 0; i < 6; i++) r(i * 120, i * 120 + 60)],
          }),
          isTrue,
        );
        expect((await rows()).length, 7);
      },
    );

    test('reports whether anything changed', () async {
      final day = {
        1: [(startMinute: 600, endMinute: 720)],
      };
      expect(await h.availability.setDays(day), isTrue);
      expect(await h.availability.setDays(day), isFalse);
    });
  });

  group('skip', () {
    test('writes Monday to Friday 18:00-21:00 once and records it', () async {
      await repo.skip();
      expect(await rows(), [for (var d = 1; d <= 5; d++) (d, 1080, 1260)]);
      expect(await repo.mark(), OnboardingMark.skipped);
      expect(
        (await h.db
                .customSelect(
                  'SELECT onboarding_completed_at AS m FROM settings',
                )
                .getSingle())
            .read<int>('m'),
        -h.now.millisecondsSinceEpoch,
      );
      await repo.skip();
      await repo.skip();
      expect(await allWindowRows(), 5, reason: 'still five rows');
    });

    test('keeps study times the student already has', () async {
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 6, startMinute: 600, endMinute: 720),
      );
      await repo.skip();
      expect(await rows(), [(6, 600, 720)]);
      expect(await repo.mark(), OnboardingMark.skipped);
    });

    test('does not write again after the flow was finished', () async {
      await repo.finish(SchedulingSettings.standard, ThemePreference.system);
      await repo.skip();
      expect(await rows(), isEmpty);
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('a failure half way leaves no study times and no mark', () async {
      final half = _HalfWayAvailability(h.db, clock: h.clock);
      final r = OnboardingRepository(h.db, clock: h.clock, availability: half);
      await expectLater(r.skip(), throwsA(isA<DatabaseWriteFailure>()));
      expect(await allWindowRows(), 0);
      expect(await repo.mark(), OnboardingMark.notStarted);
    });
  });

  group('finish', () {
    const choices = SchedulingSettings(
      preferredSessionMinutes: 25,
      breakMinutes: 5,
      dailyLimitMinutes: 120,
      examRevisionDays: 7,
    );

    test('saves the choices, the theme and the mark together', () async {
      await repo.finish(choices, ThemePreference.dark);
      final row = await h.db
          .customSelect(
            'SELECT preferred_session_minutes AS s, break_minutes AS b, '
            'daily_limit_minutes AS l, theme_mode AS t, '
            'onboarding_completed_at AS m FROM settings',
          )
          .getSingle();
      expect(row.read<int>('s'), 25);
      expect(row.read<int>('b'), 5);
      expect(row.read<int>('l'), 120);
      expect(row.read<String>('t'), 'dark');
      expect(row.read<int>('m'), h.now.millisecondsSinceEpoch);
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('a second call writes nothing', () async {
      await repo.finish(choices, ThemePreference.dark);
      h.advance(const Duration(minutes: 5));
      await repo.finish(SchedulingSettings.standard, ThemePreference.light);
      final row = await h.db
          .customSelect(
            'SELECT preferred_session_minutes AS s, theme_mode AS t, '
            'onboarding_completed_at AS m FROM settings',
          )
          .getSingle();
      expect(row.read<int>('s'), 25);
      expect(row.read<String>('t'), 'dark');
      expect(row.read<int>('m'), isNot(h.now.millisecondsSinceEpoch));
    });

    test('values outside their range are refused before any write', () async {
      for (final bad in [
        choices.copyWith(preferredSessionMinutes: 14),
        choices.copyWith(preferredSessionMinutes: 181),
        choices.copyWith(breakMinutes: 61),
        choices.copyWith(dailyLimitMinutes: 29),
        choices.copyWith(dailyLimitMinutes: 961),
      ]) {
        await expectLater(
          repo.finish(bad, ThemePreference.dark),
          throwsA(isA<InvalidInputFailure>()),
          reason: '$bad',
        );
      }
      expect(await repo.mark(), OnboardingMark.notStarted);
    });

    test('the limits themselves are accepted', () async {
      await repo.finish(
        choices.copyWith(
          preferredSessionMinutes: 15,
          breakMinutes: 0,
          dailyLimitMinutes: 30,
        ),
        ThemePreference.light,
      );
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('is refused when the settings row is gone', () async {
      await h.db.customStatement('DELETE FROM settings');
      await expectLater(
        repo.finish(choices, ThemePreference.dark),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  group('a study-time write after Skip ends the skip, in its transaction', () {
    const saturday = StudyWindowInput(
      dayOfWeek: 6,
      startMinute: 600,
      endMinute: 720,
    );

    Future<void> setMark(int value) => h.db.customStatement(
      'UPDATE settings SET onboarding_completed_at = $value',
    );

    setUp(() async => repo.skip());

    test('addWindow', () async {
      await h.availability.addWindow(saturday);
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('updateWindow', () async {
      final w = (await h.availability.windows()).first;
      await h.availability.updateWindow(
        w.id,
        const StudyWindowInput(
          dayOfWeek: 1,
          startMinute: 1080,
          endMinute: 1200,
        ),
      );
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('deleteWindow, and its undo', () async {
      final w = (await h.availability.windows()).first;
      final undo = await h.availability.deleteWindow(w.id);
      expect(await repo.mark(), OnboardingMark.done);
      await setMark(-5);
      await undo.undo();
      expect(await repo.mark(), OnboardingMark.done, reason: 'undo too');
    });

    test('copyDay, and its undo', () async {
      await h.availability.addWindow(saturday);
      await setMark(-5);
      final undo = await h.availability.copyDay(from: 6, to: [1, 2]);
      expect(await repo.mark(), OnboardingMark.done);
      await setMark(-5);
      await undo!.undo();
      expect(await repo.mark(), OnboardingMark.done, reason: 'undo too');
    });

    test('setDays', () async {
      await h.availability.setDays({
        6: [(startMinute: 600, endMinute: 720)],
      });
      expect(await repo.mark(), OnboardingMark.done);
    });

    test('a write that changes nothing leaves the skip', () async {
      await h.availability.setDays(
        StudyPreset.daysOf([StudyPreset.skipDefault]),
      );
      expect(await h.availability.copyDay(from: 1, to: [2, 3]), isNull);
      expect(await repo.mark(), OnboardingMark.skipped);
    });

    test('busy times are not study times: the skip stays', () async {
      await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-14'),
          startMinute: 600,
          endMinute: 660,
        ),
      );
      expect(await repo.mark(), OnboardingMark.skipped);
    });

    test('a refused or failed write leaves the skip', () async {
      await expectLater(
        h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: 1,
            startMinute: 1100,
            endMinute: 1200,
          ),
        ),
        throwsA(isA<InvalidInputFailure>()),
      );
      final half = _HalfWayAvailability(h.db, clock: h.clock);
      await expectLater(
        half.setDays({
          6: [(startMinute: 600, endMinute: 720)],
          7: [(startMinute: 600, endMinute: 720)],
          3: [(startMinute: 600, endMinute: 720)],
        }),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await repo.mark(), OnboardingMark.skipped, reason: 'rolled back');
    });

    test(
      'add a Saturday, delete it: times equal the default, still done',
      () async {
        final w = await h.availability.addWindow(saturday);
        await h.availability.deleteWindow(w.id);
        expect(await rows(), [for (var d = 1; d <= 5; d++) (d, 1080, 1260)]);
        expect(await repo.mark(), OnboardingMark.done);
      },
    );
  });

  group('acknowledgeSkip', () {
    test('turns skipped into done, and only that', () async {
      await repo.acknowledgeSkip();
      expect(await repo.mark(), OnboardingMark.notStarted);
      await repo.skip();
      await repo.acknowledgeSkip();
      expect(await repo.mark(), OnboardingMark.done);
    });
  });

  test(
    'the mark changes no scheduling input: no "plan needs attention"',
    () async {
      final before = await h.db
          .customSelect('SELECT value FROM data_version')
          .getSingle();
      await repo.begin();
      final after = await h.db
          .customSelect('SELECT value FROM data_version')
          .getSingle();
      expect(after.read<int>('value'), before.read<int>('value'));
    },
  );
}
