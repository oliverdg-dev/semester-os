import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../planner/application/plan_providers.dart';
import '../domain/availability.dart';
import 'study_times_copy.dart';

/// Adds or edits one study time of [day]. Closes with a [FormOutcome] for the
/// editor to confirm (or offer Undo for a delete).
class StudyTimeFormScreen extends ConsumerStatefulWidget {
  const StudyTimeFormScreen({super.key, required this.day, this.window});

  /// ISO weekday (1 = Monday).
  final int day;

  /// The time being edited, or null for a new one.
  final StudyWindow? window;

  @override
  ConsumerState<StudyTimeFormScreen> createState() =>
      _StudyTimeFormScreenState();
}

class _StudyTimeFormScreenState extends ConsumerState<StudyTimeFormScreen> {
  /// A new study time starts on a typical evening.
  static const _defaultStart = 18 * 60;
  static const _defaultEnd = 21 * 60;

  late int _start = widget.window?.startMinute ?? _defaultStart;
  late int _end = widget.window?.endMinute ?? _defaultEnd;
  late final (int, int) _initial = (_start, _end);
  String? _endError;
  String? _dayError;
  bool _busy = false;
  bool _done = false;

  bool get _editing => widget.window != null;
  bool get _dirty => !_done && (_start, _end) != _initial;

  Future<void> _pickStart() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _start,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = picked;
      _endError = _dayError = null;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _end % AppLimits.minutesPerDay,
    );
    if (picked == null || !mounted) return;
    setState(() {
      // The wheel has no 24:00: midnight after a start reads as the day's end.
      _end = picked == 0 && _start > 0 ? AppLimits.minutesPerDay : picked;
      _endError = _dayError = null;
    });
  }

  StudyWindowInput get _input => StudyWindowInput(
    dayOfWeek: widget.day,
    startMinute: _start,
    endMinute: _end,
    isEnabled: widget.window?.isEnabled ?? true,
  );

  void _showIssues(Iterable<FieldIssue> issues) {
    String? end;
    String? day;
    for (final issue in issues) {
      final message = StudyTimesCopy.issueMessage(issue, day: widget.day);
      if (message == null) continue;
      if (issue.field == StudyWindowInput.dayOfWeekField) {
        day ??= message;
      } else {
        end ??= message;
      }
    }
    setState(() {
      _endError = end;
      _dayError = day;
    });
  }

  Future<void> _save() async {
    final repo = ref.read(availabilityRepositoryProvider);
    setState(() => _busy = true);
    try {
      if (_editing) {
        await repo.updateWindow(widget.window!.id, _input);
      } else {
        await repo.addWindow(_input);
      }
      if (!mounted) return;
      _finish(
        FormOutcome(_editing ? StudyTimesCopy.saved : StudyTimesCopy.added),
      );
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues);
    } on Object catch (error, stack) {
      // Everything entered stays on screen; the student can retry.
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final w = widget.window!;
    final ok = await showConfirmDialog(
      context,
      title: StudyTimesCopy.deleteStudyTimeTitle,
      message: StudyTimesCopy.deleteMessage(
        '${StudyTimesCopy.dayName(w.dayOfWeek)}, '
        '${formatMinuteRange(w.startMinute, w.endMinute)}',
      ),
      confirmLabel: StudyTimesCopy.deleteConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final token = await ref
          .read(availabilityRepositoryProvider)
          .deleteWindow(widget.window!.id);
      if (!mounted) return;
      _finish(FormOutcome(token.description, undo: token));
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish(FormOutcome outcome) {
    // Saved or deleted: leaving is not a loss, so no "Discard changes?".
    _done = true;
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      hasChanges: _dirty,
      child: DetailScaffold(
        title: _editing ? StudyTimesCopy.editTitle : StudyTimesCopy.addTitle,
        actions: [
          BarTextButton(
            label: StudyTimesCopy.save,
            onPressed: _busy ? null : _save,
          ),
        ],
        body: FormPage(
          children: [
            FormSection(
              header: StudyTimesCopy.dayName(widget.day),
              children: [
                PickerField(
                  label: StudyTimesCopy.start,
                  value: formatMinuteOfDay(_start),
                  onTap: _pickStart,
                ),
                PickerField(
                  label: StudyTimesCopy.end,
                  value: formatMinuteOfDay(_end),
                  onTap: _pickEnd,
                  errorText: _endError,
                  helperText: StudyTimesCopy.endHelper,
                ),
                if (_dayError != null)
                  FormBlock(child: FieldError(message: _dayError!)),
              ],
            ),
            if (_editing)
              FormSection(
                children: [
                  InlineActionButton(
                    label: StudyTimesCopy.deleteStudyTime,
                    icon: Icons.delete_outline,
                    iosIcon: CupertinoIcons.delete,
                    onPressed: _busy ? null : _delete,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
