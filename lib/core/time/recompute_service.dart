import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'civil_time.dart';
import 'clock_provider.dart';
import 'zone_converter.dart';

/// The phone's current offset from UTC and the OS name of its time zone.
typedef TimeZoneReading = ({Duration offset, String name});

/// Reads the zone the phone is in right now. Injected so a test can change
/// zone without touching the host.
typedef TimeZoneProbe = TimeZoneReading Function(DateTime now);

/// The OS's own answer (`DateTime.timeZoneOffset` and `timeZoneName`, which on
/// a real clock is the local zone).
TimeZoneReading osTimeZone(DateTime now) =>
    (offset: now.timeZoneOffset, name: now.timeZoneName);

/// Why derived state must be recomputed (ARCHITECTURE §6).
enum RecomputeReason {
  /// The app came back to the foreground.
  resumed,

  /// A screen's timer reached an instant that derived state depends on (a
  /// planned session's end, midnight).
  clockTick,

  /// The local calendar date is not the one last seen.
  dateChanged,

  /// The UTC offset or the zone name is not the one last seen.
  timeZoneChanged,
}

/// One recompute: what triggered it and the values it saw.
final class RecomputeEvent {
  const RecomputeEvent({
    required this.reasons,
    required this.at,
    required this.date,
    required this.zone,
  });

  final Set<RecomputeReason> reasons;
  final DateTime at;

  /// The local civil date at [at].
  final CivilDate date;
  final TimeZoneReading zone;

  bool get dateChanged => reasons.contains(RecomputeReason.dateChanged);
  bool get timeZoneChanged => reasons.contains(RecomputeReason.timeZoneChanged);
}

/// Notices that "now" moved to another local date or time zone, and that the
/// app came back, so derived state is recomputed: missed sessions, Today,
/// nudges (ARCHITECTURE §6). Independent of the widget lifecycle: [check] is
/// plain code with an injected clock, zone and probe; [LifecycleRecompute]
/// calls it on resume, and between [follow] and [unfollow] one timer calls it
/// at the next local midnight.
///
/// Planned sessions are instants and keep their meaning across a zone change;
/// civil values (deadlines, study times, busy times) keep their local
/// meaning. What changes is derived from "now": the set of missed sessions,
/// which sessions are today, whether a nudge is due.
class RecomputeService {
  RecomputeService({
    required this._clock,
    required this._zone,
    this._probe = osTimeZone,
  }) {
    final now = _clock.now();
    _date = _zone.fromInstant(now.toUtc().millisecondsSinceEpoch).date;
    _reading = _probe(now);
  }

  final Clock _clock;
  final ZoneConverter _zone;
  final TimeZoneProbe _probe;
  final _events = StreamController<RecomputeEvent>.broadcast();

  late CivilDate _date;
  late TimeZoneReading _reading;
  Timer? _midnight;
  bool _following = false;

  /// Keeps one timer on the next local midnight, moved by every [check] (so a
  /// resume, a zone change or a clock change re-aims it). A change of zone or
  /// clock is only noticed by a check; nothing polls for it.
  void follow() {
    _following = true;
    _arm();
  }

  /// No timer until [follow] again (the app is in the background).
  void unfollow() {
    _following = false;
    _midnight?.cancel();
    _midnight = null;
  }

  void _arm() {
    _midnight?.cancel();
    final now = _clock.now().toUtc().millisecondsSinceEpoch;
    final tomorrow = _zone.fromInstant(now).date.addDays(1);
    final wait = _zone.toInstant(CivilDateTime(tomorrow, 0)) - now;
    // Never zero, so a strange zone rule cannot spin.
    _midnight = Timer(Duration(milliseconds: wait > 0 ? wait : 1000), check);
  }

  /// Every recompute, in order.
  Stream<RecomputeEvent> get events => _events.stream;

  /// The local date and zone seen last.
  CivilDate get lastDate => _date;

  /// Compares now with what was seen last and publishes an event when there is
  /// a reason: [resumed] (the app returned to the foreground, always a
  /// reason, because time passed), [tick] (a screen timer fired), a different
  /// local date, or a different offset or zone name. Returns the event, or null
  /// when nothing changed.
  RecomputeEvent? check({bool resumed = false, bool tick = false}) {
    final now = _clock.now();
    final date = _zone.fromInstant(now.toUtc().millisecondsSinceEpoch).date;
    final reading = _probe(now);
    final reasons = <RecomputeReason>{
      if (resumed) RecomputeReason.resumed,
      if (tick) RecomputeReason.clockTick,
      if (date != _date) RecomputeReason.dateChanged,
      if (reading.offset != _reading.offset || reading.name != _reading.name)
        RecomputeReason.timeZoneChanged,
    };
    _date = date;
    _reading = reading;
    if (_following) _arm();
    if (reasons.isEmpty) return null;
    final event = RecomputeEvent(
      reasons: reasons,
      at: now,
      date: date,
      zone: reading,
    );
    if (!_events.isClosed) _events.add(event);
    return event;
  }

  void dispose() {
    unfollow();
    unawaited(_events.close());
  }
}

/// The zone probe the app uses (the OS's answer); tests override it.
final timeZoneProbeProvider = Provider<TimeZoneProbe>((ref) => osTimeZone);

final recomputeServiceProvider = Provider<RecomputeService>((ref) {
  final service = RecomputeService(
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    probe: ref.watch(timeZoneProbeProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Counts recomputes. Providers that derive from "now" (missed sessions,
/// Today) watch it, so they run again on resume, a date change and a zone
/// change.
final recomputeRevisionProvider = NotifierProvider<_Revision, int>(
  _Revision.new,
);

class _Revision extends Notifier<int> {
  @override
  int build() {
    final subscription = ref
        .watch(recomputeServiceProvider)
        .events
        .listen((_) => state++);
    ref.onDispose(subscription.cancel);
    return 0;
  }
}

/// Calls [RecomputeService.check] when the app resumes, and lets the service
/// follow midnight only while the app is not paused. The only widget-world
/// piece; it holds no UI.
class LifecycleRecompute with WidgetsBindingObserver {
  LifecycleRecompute(this._service);

  final RecomputeService _service;

  void attach() {
    WidgetsBinding.instance.addObserver(this);
    _service.follow();
  }

  void detach() {
    WidgetsBinding.instance.removeObserver(this);
    _service.unfollow();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _service.unfollow();
    if (state == AppLifecycleState.resumed) {
      _service
        ..follow()
        ..check(resumed: true);
    }
  }
}

/// Keeps a [LifecycleRecompute] attached while something watches it. The app
/// root reads it once at start.
final lifecycleRecomputeProvider = Provider<LifecycleRecompute>((ref) {
  final hook = LifecycleRecompute(ref.watch(recomputeServiceProvider))
    ..attach();
  ref.onDispose(hook.detach);
  return hook;
});
