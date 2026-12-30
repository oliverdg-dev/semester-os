import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';

import '../../support/fake_zones.dart';

/// A phone whose clock and zone the test moves by hand.
class _Phone {
  _Phone({String utc = '2026-10-14T15:30:00', Duration? offset, String? name})
    : now = DateTime.parse('${utc}Z'),
      offset = offset ?? const Duration(hours: 8),
      name = name ?? 'PST8';

  DateTime now;
  Duration offset;
  String name;

  late final Clock clock = Clock(() => now);

  /// The converter reads the current offset, like [LocalZoneConverter] does.
  late final ZoneConverter zone = OffsetZoneConverter((_) => offset);

  TimeZoneReading probe(DateTime _) => (offset: offset, name: name);

  RecomputeService service() =>
      RecomputeService(clock: clock, zone: zone, probe: probe);

  void setLocal(String isoLocal) {
    // The instant that shows [isoLocal] on this phone's wall clock.
    now = DateTime.parse('${isoLocal}Z').subtract(offset);
  }
}

void main() {
  group('RecomputeService', () {
    test('nothing changed and not resumed: no event', () {
      final phone = _Phone();
      final service = phone.service();
      final seen = <RecomputeEvent>[];
      service.events.listen(seen.add);
      phone.now = phone.now.add(const Duration(minutes: 5));
      expect(service.check(), isNull);
      expect(seen, isEmpty);
    });

    test('resume always recomputes, with the resumed reason only', () {
      final phone = _Phone();
      final service = phone.service();
      final event = service.check(resumed: true)!;
      expect(event.reasons, {RecomputeReason.resumed});
      expect(event.dateChanged, isFalse);
      expect(event.timeZoneChanged, isFalse);
    });

    test('a fake clock crossing local midnight changes the date once', () {
      final phone = _Phone()..setLocal('2026-10-14T23:50:00');
      final service = phone.service();
      expect(service.lastDate.toIso(), '2026-10-14');

      phone.setLocal('2026-10-14T23:59:59');
      expect(service.check(), isNull, reason: 'still the same day');

      phone.setLocal('2026-10-15T00:00:00');
      final event = service.check()!;
      expect(event.reasons, {RecomputeReason.dateChanged});
      expect(event.date.toIso(), '2026-10-15');
      expect(service.lastDate.toIso(), '2026-10-15');

      phone.setLocal('2026-10-15T00:30:00');
      expect(service.check(), isNull, reason: 'the new date is the baseline');
    });

    test('resuming after midnight reports both reasons', () {
      final phone = _Phone()..setLocal('2026-10-14T23:50:00');
      final service = phone.service();
      phone.setLocal('2026-10-15T07:00:00');
      expect(service.check(resumed: true)!.reasons, {
        RecomputeReason.resumed,
        RecomputeReason.dateChanged,
      });
    });

    test('an offset change is a time-zone change', () {
      final phone = _Phone(offset: const Duration(hours: 8), name: 'PST');
      final service = phone.service();
      phone.offset = const Duration(hours: 9); // same name, new offset
      final event = service.check()!;
      expect(event.reasons, contains(RecomputeReason.timeZoneChanged));
      expect(event.zone.offset, const Duration(hours: 9));
      expect(service.check(), isNull);
    });

    test(
      'a different zone name with the same offset is a time-zone change',
      () {
        final phone = _Phone(
          offset: const Duration(hours: 8),
          name: '+08 Manila',
        );
        final service = phone.service();
        phone.name = '+08 Singapore';
        expect(service.check()!.reasons, {RecomputeReason.timeZoneChanged});
        expect(service.check(), isNull, reason: 'the new name is remembered');
      },
    );

    test('a daylight-saving change moves the offset and recomputes', () {
      final phone = _Phone(
        utc: '2026-11-01T05:30:00', // 01:30 EDT on fall-back day
        offset: const Duration(hours: -4),
        name: 'EDT',
      );
      final service = phone.service();
      phone.now = DateTime.parse('2026-11-01T06:30:00Z'); // 01:30 EST
      phone.offset = const Duration(hours: -5);
      phone.name = 'EST';
      final event = service.check()!;
      expect(event.timeZoneChanged, isTrue);
      expect(event.dateChanged, isFalse, reason: 'still 1 November');
    });

    test('flying west can change the date and the zone at once', () {
      // 17:00 UTC: 01:00 on the 15th in Manila, 10:00 on the 14th in LA.
      final phone = _Phone(utc: '2026-10-14T17:00:00');
      final service = phone.service();
      expect(service.lastDate.toIso(), '2026-10-15');
      phone.offset = const Duration(hours: -7);
      phone.name = 'PDT';
      final event = service.check()!;
      expect(event.reasons, {
        RecomputeReason.timeZoneChanged,
        RecomputeReason.dateChanged,
      });
      expect(event.date, CivilDate.parse('2026-10-14'));
    });

    test('a screen timer can force a recompute with a tick', () {
      final phone = _Phone();
      final service = phone.service();
      expect(service.check(tick: true)!.reasons, {RecomputeReason.clockTick});
    });

    test('events are published in order on the stream', () async {
      final phone = _Phone()..setLocal('2026-10-14T23:59:00');
      final service = phone.service();
      final reasons = <Set<RecomputeReason>>[];
      service.events.listen((e) => reasons.add(e.reasons));
      service.check(resumed: true);
      phone.setLocal('2026-10-15T00:01:00');
      service.check();
      phone.offset = const Duration(hours: 9);
      service.check();
      await pumpEventQueue();
      expect(reasons, [
        {RecomputeReason.resumed},
        {RecomputeReason.dateChanged},
        {RecomputeReason.timeZoneChanged},
      ]);
    });

    test('a disposed service ignores checks', () {
      final service = _Phone().service()..dispose();
      expect(() => service.check(resumed: true), returnsNormally);
    });
  });

  group('providers', () {
    ProviderContainer containerFor(_Phone phone) {
      final c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(phone.clock),
          zoneConverterProvider.overrideWithValue(phone.zone),
          timeZoneProbeProvider.overrideWithValue(phone.probe),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test(
      'the revision counts recomputes, so derived providers run again',
      () async {
        final phone = _Phone()..setLocal('2026-10-14T23:50:00');
        final c = containerFor(phone);
        final seen = <int>[];
        c.listen(recomputeRevisionProvider, (_, n) => seen.add(n));
        final service = c.read(recomputeServiceProvider);
        expect(c.read(recomputeRevisionProvider), 0);

        service.check(); // nothing changed
        await pumpEventQueue();
        expect(seen, isEmpty);

        phone.setLocal('2026-10-15T00:05:00');
        service.check();
        await pumpEventQueue();
        phone.offset = const Duration(hours: 9);
        service.check(resumed: true);
        await pumpEventQueue();
        expect(seen, [1, 2]);
      },
    );
  });

  group('lifecycle hook', () {
    testWidgets('only a resume recomputes', (tester) async {
      final phone = _Phone();
      final service = phone.service();
      final events = <RecomputeEvent>[];
      service.events.listen(events.add);
      final hook = LifecycleRecompute(service)..attach();
      addTearDown(hook.detach);

      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump();
      expect(events, isEmpty);

      phone.now = phone.now.add(const Duration(hours: 9));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(events, hasLength(1));
      expect(events.single.reasons, contains(RecomputeReason.resumed));
      expect(events.single.reasons, contains(RecomputeReason.dateChanged));
      hook.detach(); // the midnight timer must not outlive the test
    });

    testWidgets('detach stops it, and the provider detaches on dispose', (
      tester,
    ) async {
      final phone = _Phone();
      final c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(phone.clock),
          zoneConverterProvider.overrideWithValue(phone.zone),
          timeZoneProbeProvider.overrideWithValue(phone.probe),
        ],
      );
      final events = <RecomputeEvent>[];
      c.read(recomputeServiceProvider).events.listen(events.add);
      c.read(lifecycleRecomputeProvider);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(events, hasLength(1));

      c.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(events, hasLength(1), reason: 'no observer left after dispose');
    });
  });

  group('the midnight timer', () {
    /// Moves the phone's clock and the test's timers together.
    Future<void> elapse(WidgetTester tester, _Phone phone, Duration by) async {
      phone.now = phone.now.add(by);
      await tester.pump(by);
    }

    (RecomputeService, LifecycleRecompute, List<RecomputeEvent>) running(
      _Phone phone, {
      RecomputeService? service,
    }) {
      final s = service ?? phone.service();
      final events = <RecomputeEvent>[];
      s.events.listen(events.add);
      final hook = LifecycleRecompute(s)..attach();
      return (s, hook, events);
    }

    testWidgets('fires at local midnight, and again the next night', (
      tester,
    ) async {
      final phone = _Phone()..setLocal('2026-10-14T23:59:00');
      final (_, hook, events) = running(phone);
      await elapse(tester, phone, const Duration(seconds: 59));
      expect(events, isEmpty);
      await elapse(tester, phone, const Duration(seconds: 2));
      expect(events.single.reasons, {RecomputeReason.dateChanged});
      expect(events.single.date, CivilDate.parse('2026-10-15'));
      await elapse(tester, phone, const Duration(hours: 24));
      expect(events, hasLength(2));
      hook.detach();
    });

    for (final (day, hours) in [('2027-03-14', 23), ('2026-11-01', 25)]) {
      testWidgets('the $hours hour day of $day', (tester) async {
        final zone = newYork();
        final phone = _Phone();
        phone.now = DateTime.fromMillisecondsSinceEpoch(
          zone.toInstant(CivilDateTime(CivilDate.parse(day), 0)),
          isUtc: true,
        ).add(const Duration(seconds: 30));
        final service = RecomputeService(
          clock: phone.clock,
          zone: zone,
          probe: (at) =>
              (offset: zone.offsetAt(at.millisecondsSinceEpoch), name: 'NY'),
        );
        final (_, hook, events) = running(phone, service: service);
        await elapse(tester, phone, Duration(hours: hours, minutes: -1));
        expect(events.where((e) => e.dateChanged), isEmpty);
        await elapse(tester, phone, const Duration(seconds: 31));
        expect(events.where((e) => e.dateChanged), hasLength(1));
        hook.detach();
      });
    }

    testWidgets('a zone change seen by a check moves the timer', (
      tester,
    ) async {
      final phone = _Phone()..setLocal('2026-10-14T20:00:00');
      final (service, hook, events) = running(phone);
      phone.offset = const Duration(hours: 10); // now 22:00
      service.check();
      await tester.pump();
      events.clear();
      await elapse(tester, phone, const Duration(hours: 2, seconds: 1));
      expect(events.single.dateChanged, isTrue);
      hook.detach();
    });

    testWidgets('a clock set back waits for the real midnight', (tester) async {
      final phone = _Phone()..setLocal('2026-10-14T23:00:00');
      final (_, hook, events) = running(phone);
      phone.now = phone.now.subtract(const Duration(hours: 2)); // 21:00
      await elapse(tester, phone, const Duration(hours: 1)); // fires: 22:00
      expect(events, isEmpty);
      await elapse(tester, phone, const Duration(hours: 2, seconds: 1));
      expect(events.single.dateChanged, isTrue);
      hook.detach();
    });

    testWidgets('paused over midnight: one recompute, on resume', (
      tester,
    ) async {
      final phone = _Phone()..setLocal('2026-10-14T23:00:00');
      final (_, hook, events) = running(phone);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await elapse(tester, phone, const Duration(hours: 3));
      expect(events, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(events, hasLength(1));
      // And it follows the next midnight again.
      await elapse(tester, phone, const Duration(hours: 22, seconds: 1));
      expect(events, hasLength(2));
      hook.detach();
    });

    testWidgets('dispose leaves no timer behind', (tester) async {
      final phone = _Phone();
      final service = phone.service()..follow();
      service.dispose();
      // testWidgets fails on a pending timer.
    });
  });
}
