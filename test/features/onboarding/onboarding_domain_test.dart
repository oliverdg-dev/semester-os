import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';

StudyWindow window(int day, int start, int end, {bool enabled = true}) =>
    StudyWindow(
      id: 'w$day-$start',
      dayOfWeek: day,
      startMinute: start,
      endMinute: end,
      isEnabled: enabled,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  group('OnboardingMark', () {
    test('decodes the stored column: null, 0, negative, positive', () {
      expect(OnboardingMark.decode(null), OnboardingMark.notStarted);
      expect(OnboardingMark.decode(0), OnboardingMark.started);
      expect(OnboardingMark.decode(-1), OnboardingMark.skipped);
      expect(OnboardingMark.decode(-1790000000000), OnboardingMark.skipped);
      expect(OnboardingMark.decode(1), OnboardingMark.done);
      expect(OnboardingMark.decode(1790000000000), OnboardingMark.done);
    });

    test('encodes what decode reads back', () {
      const now = 1790000000000;
      for (final mark in [
        OnboardingMark.started,
        OnboardingMark.skipped,
        OnboardingMark.done,
      ]) {
        expect(OnboardingMark.decode(OnboardingMark.encode(mark, now)), mark);
      }
      expect(OnboardingMark.encode(OnboardingMark.skipped, now), -now);
      expect(OnboardingMark.encode(OnboardingMark.done, now), now);
      expect(
        () => OnboardingMark.encode(OnboardingMark.notStarted, now),
        throwsArgumentError,
      );
    });
  });

  test('a clock at or before 1970 cannot swap skipped, done and started', () {
    for (final now in [0, -5, 1]) {
      final skipped = OnboardingMark.encode(OnboardingMark.skipped, now);
      final done = OnboardingMark.encode(OnboardingMark.done, now);
      expect(skipped, -1, reason: 'now $now');
      expect(done, 1, reason: 'now $now');
      expect(OnboardingMark.decode(skipped), OnboardingMark.skipped);
      expect(OnboardingMark.decode(done), OnboardingMark.done);
      expect(OnboardingMark.encode(OnboardingMark.started, now), 0);
    }
  });

  group('onboardingNeeded', () {
    test('an install with no mark decides by its data', () {
      expect(
        onboardingNeeded(OnboardingMark.notStarted, hasData: false),
        isTrue,
      );
      expect(
        onboardingNeeded(OnboardingMark.notStarted, hasData: true),
        isFalse,
        reason: 'an upgrade from an earlier build never sees it',
      );
    });

    test('started is offered again, whatever the data says', () {
      expect(onboardingNeeded(OnboardingMark.started, hasData: false), isTrue);
      expect(
        onboardingNeeded(OnboardingMark.started, hasData: true),
        isTrue,
        reason: 'study times written by onboarding itself are data too',
      );
    });

    test('skipped and done are over', () {
      for (final mark in [OnboardingMark.skipped, OnboardingMark.done]) {
        expect(onboardingNeeded(mark, hasData: false), isFalse);
        expect(onboardingNeeded(mark, hasData: true), isFalse);
      }
    });
  });

  group('presets', () {
    test('Weekday evenings is Monday to Friday 18:00-21:00', () {
      final days = StudyPreset.daysOf([StudyPreset.weekdayEvenings]);
      expect(days.keys, [1, 2, 3, 4, 5]);
      for (final ranges in days.values) {
        expect(ranges, [(startMinute: 1080, endMinute: 1260)]);
      }
    });

    test('Weekends is Saturday and Sunday 10:00-16:00', () {
      final days = StudyPreset.daysOf([StudyPreset.weekends]);
      expect(days.keys, [6, 7]);
      for (final ranges in days.values) {
        expect(ranges, [(startMinute: 600, endMinute: 960)]);
      }
    });

    test('both together cover every day once, and the labels are the '
        'documented ones', () {
      expect(StudyPreset.daysOf(StudyPreset.values).keys.toList()..sort(), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
      ]);
      expect(StudyPreset.weekdayEvenings.label, 'Weekday evenings 18–21');
      expect(StudyPreset.weekends.label, 'Weekends 10–16');
    });

    test('Skip writes the weekday evenings preset', () {
      expect(StudyPreset.skipDefault, StudyPreset.weekdayEvenings);
    });

    test('every preset window is valid by the editor\'s rules', () {
      for (final p in StudyPreset.values) {
        for (final day in p.days) {
          expect(
            StudyWindowInput(
              dayOfWeek: day,
              startMinute: p.range.startMinute,
              endMinute: p.range.endMinute,
            ).validate(),
            isEmpty,
          );
        }
      }
    });
  });

  group('choices', () {
    test('every option is inside its AppLimits range', () {
      for (final m in OnboardingChoices.sessionMinutes) {
        expect(
          m,
          inInclusiveRange(
            AppLimits.sessionMinMinutes,
            AppLimits.sessionMaxMinutes,
          ),
        );
      }
      for (final m in OnboardingChoices.breakMinutes) {
        expect(m, inInclusiveRange(0, AppLimits.breakMaxMinutes));
      }
      for (final m in OnboardingChoices.dailyLimitMinutes) {
        expect(
          m,
          inInclusiveRange(
            AppLimits.dailyLimitMinMinutes,
            AppLimits.dailyLimitMaxMinutes,
          ),
        );
      }
    });

    test('the defaults are the documented ones', () {
      expect(OnboardingChoices.defaults.preferredSessionMinutes, 50);
      expect(OnboardingChoices.defaults.breakMinutes, 10);
      expect(OnboardingChoices.defaults.dailyLimitMinutes, 240);
      expect(OnboardingChoices.sessionMinutes, contains(50));
      expect(OnboardingChoices.breakMinutes, contains(10));
      expect(OnboardingChoices.dailyLimitMinutes, contains(240));
    });
  });
}
