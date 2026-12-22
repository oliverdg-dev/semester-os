import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../planner/presentation/plan_copy.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/session_placement.dart';
import '../application/session_providers.dart';
import '../domain/session_allows.dart';
import '../domain/study_session.dart';
import 'session_copy.dart';

/// Edit time (UX_FLOWS §6 "Session detail"): a date, a start and an end for a
/// planned session. Saving pins it. An overlap (SEM-SESSION-003) or a time
/// outside the study times (SEM-SESSION-004) shows inline, with its code, as
/// soon as the time is picked and again if Save is refused; the input is kept.
/// Going past the daily limit only warns ("This goes past your daily limit")
/// and saves. An end before the start means the next day (a session across
/// midnight); an end equal to the start is refused.
class SessionEditTimeScreen extends ConsumerWidget {
  const SessionEditTimeScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(studySessionsProvider);
    StudySession? session;
    for (final s in sessions.value ?? const <StudySession>[]) {
      if (s.id == id) session = s;
    }
    final nowMs = ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch;
    final Widget body;
    if (sessions.hasError && !sessions.hasValue) {
      body = ErrorState(
        error: sessions.error!,
        goToToday: true,
        onRetry: () => ref.invalidate(studySessionsProvider),
      );
    } else if (!sessions.hasValue) {
      body = const DelayedProgress();
    } else if (session == null) {
      body = const _Notice(SessionCopy.gone, SessionCopy.goneHint);
    } else if (!SessionAllows.of(session, nowMs).editTime) {
      final failure = const SessionTransitionFailure();
      body = _Notice(failure.userMessage, 'Error code ${failure.code}');
    } else {
      return _EditForm(session: session);
    }
    return DetailScaffold(title: SessionCopy.editTimeTitle, body: body);
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.headline, this.message);

  final String headline;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.gutterCompact),
    child: EmptyState(headline: headline, message: message),
  );
}

class _EditForm extends ConsumerStatefulWidget {
  const _EditForm({required this.session});

  final StudySession session;

  @override
  ConsumerState<_EditForm> createState() => _EditFormState();
}

class _EditFormState extends ConsumerState<_EditForm> {
  late final ZoneConverter _zone = ref.read(zoneConverterProvider);
  late final CivilDateTime _from = _zone.fromInstant(
    widget.session.plannedStart.millisecondsSinceEpoch,
  );
  late final CivilDateTime _to = _zone.fromInstant(
    widget.session.plannedEnd.millisecondsSinceEpoch,
  );

  late CivilDate _date = _from.date;
  late int _start = _from.minuteOfDay;

  /// The end as a minute of the day; before the start it means the next day.
  late int _end = _to.minuteOfDay;

  PlacementCheck? _check;
  String? _saveError;
  int _epoch = 0;
  bool _saving = false;
  bool _done = false;

  String get _initial =>
      '${_from.date}|${_from.minuteOfDay}|${_to.minuteOfDay}';
  bool get _dirty => !_done && '$_date|$_start|$_end' != _initial;
  bool get _endEqualsStart => _end == _start;

  int _instant(CivilDate date, int minute) =>
      _zone.toInstant(CivilDateTime(date, minute));

  DateTime _utc(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  DateTime get _startUtc => _utc(_instant(_date, _start));
  DateTime get _endUtc =>
      _utc(_instant(_end < _start ? _date.addDays(1) : _date, _end));

  /// Reads what the picked time would hit, so the error shows before Save.
  Future<void> _recheck() async {
    final epoch = ++_epoch;
    if (_endEqualsStart) {
      setState(() => _check = null);
      return;
    }
    try {
      final check = await ref
          .read(sessionServiceProvider)
          .checkEditTime(widget.session.id, _startUtc, _endUtc);
      if (mounted && epoch == _epoch) setState(() => _check = check);
    } on Object {
      // A read that fails shows nothing; Save reports its own failure.
      if (mounted && epoch == _epoch) setState(() => _check = null);
    }
  }

  void _changed() {
    setState(() => _saveError = null);
    _recheck();
  }

  Future<void> _pickDate() async {
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _date,
    );
    if (picked == null || !mounted) return;
    _date = picked;
    _changed();
  }

  Future<void> _pickStart() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _start,
    );
    if (picked == null || !mounted) return;
    _start = picked;
    _changed();
  }

  Future<void> _pickEnd() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _end,
    );
    if (picked == null || !mounted) return;
    _end = picked;
    _changed();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final result = await ref
          .read(sessionServiceProvider)
          .editTime(widget.session.id, start: _startUtc, end: _endUtc);
      if (!mounted) return;
      showConfirmationSnackBar(
        context,
        result.overDailyLimit
            ? '${SessionCopy.timeSaved} ${SessionCopy.overLimit}.'
            : SessionCopy.timeSaved,
      );
      _done = true;
      Navigator.of(context).pop();
    } on Object catch (error, stack) {
      if (!mounted) return;
      // What the student can fix stays inline with its code; the rest is a
      // snackbar. The input is kept either way.
      if (error is SessionOverlapFailure ||
          error is SessionOutsideStudyTimesFailure ||
          error is InvalidInputFailure) {
        final message = failureMessage(ref, error, stack);
        // Something took the time since the last check: read again, so the
        // error can name it.
        if (error is SessionOverlapFailure) {
          await _recheck();
          if (!mounted) return;
        }
        final named =
            error is SessionOverlapFailure &&
            (_check?.blockedByOverlap ?? false);
        setState(() => _saveError = named ? null : message);
      } else {
        reportFailure(context, ref, error, stack);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The inline error under the end row: a refused save, the live check, or
  /// an end that is not after the start.
  String? _error(Map<String, String> titles) {
    if (_saveError != null) return _saveError;
    if (_endEqualsStart) return SessionCopy.endAfterStart;
    final check = _check;
    if (check == null) return null;
    const overlap = SessionOverlapFailure();
    const outside = SessionOutsideStudyTimesFailure();
    if (check.overlapping case final other?) {
      final (start, end) = blockedInterval(other);
      final from = _zone.fromInstant(start);
      final when =
          '${formatCivilDate(from.date)}, '
          '${PlanCopy.sessionRange(from, _zone.fromInstant(end))}';
      final text = other.isParked
          ? SessionCopy.overlapsParked(titles[other.taskId], when)
          : SessionCopy.overlaps(titles[other.taskId], when);
      return '$text (${overlap.code})';
    }
    if (check.blockedByStudyTimes) {
      return '${outside.userMessage} (${outside.code})';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The named session can be finished, moved or deleted while the form is
    // open: check again, so the error follows.
    ref.listen(studySessionsProvider, (_, _) {
      if (_check != null) _recheck();
    });
    final error = _error({
      for (final i
          in ref.watch(taskListProvider).value ?? const <TaskListItem>[])
        i.task.id: i.task.title,
    });
    final warn = _check?.overDailyLimit == true && error == null;
    final capacity = context.semantic.capacity;
    final ios = isCupertinoPlatform(theme.platform);
    final today = _zone
        .fromInstant(ref.read(clockProvider).now().millisecondsSinceEpoch)
        .date;
    return UnsavedChangesGuard(
      hasChanges: _dirty,
      child: DetailScaffold(
        title: SessionCopy.editTimeTitle,
        actions: [
          BarTextButton(
            label: SessionCopy.save,
            onPressed: _saving ? null : _save,
          ),
        ],
        body: FormPage(
          children: [
            FormSection(
              footer: SessionCopy.editTimeFooter,
              children: [
                PickerField(
                  label: SessionCopy.date,
                  value: _dayLabel(_date, today),
                  onTap: _pickDate,
                ),
                PickerField(
                  label: SessionCopy.starts,
                  value: formatMinuteOfDay(_start),
                  onTap: _pickStart,
                ),
                PickerField(
                  label: SessionCopy.ends,
                  value: _end < _start
                      ? SessionCopy.endNextDay(formatMinuteOfDay(_end))
                      : formatMinuteOfDay(_end),
                  onTap: _pickEnd,
                  errorText: error,
                  helperText: SessionCopy.endsNextDay,
                ),
                if (warn)
                  FormBlock(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            ios
                                ? CupertinoIcons.exclamationmark_triangle
                                : Icons.warning_amber,
                            size: 20,
                            color: capacity,
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              SessionCopy.overLimit,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: capacity,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _dayLabel(CivilDate date, CivilDate today) {
    final text = formatCivilDate(date);
    if (date == today) return 'Today, $text';
    if (date == today.addDays(1)) return 'Tomorrow, $text';
    return text;
  }
}
