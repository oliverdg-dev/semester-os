import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../planner/application/plan_providers.dart';
import '../../tasks/presentation/widgets/deadline_fields.dart';
import '../domain/availability.dart';
import 'study_times_copy.dart';

/// Adds or edits one one-off busy time: a date, a start and end, and a note.
/// Closes with a [FormOutcome] for the editor to confirm.
class BusyTimeFormScreen extends ConsumerStatefulWidget {
  const BusyTimeFormScreen({super.key, required this.today, this.busy});

  final CivilDate today;

  /// The busy time being edited, or null for a new one.
  final BusyTime? busy;

  @override
  ConsumerState<BusyTimeFormScreen> createState() => _BusyTimeFormScreenState();
}

class _BusyTimeFormScreenState extends ConsumerState<BusyTimeFormScreen> {
  static const _defaultStart = 9 * 60;
  static const _defaultEnd = 10 * 60;

  late CivilDate _date = widget.busy?.date ?? widget.today;
  late int _start = widget.busy?.startMinute ?? _defaultStart;
  late int _end = widget.busy?.endMinute ?? _defaultEnd;
  late final TextEditingController _note = TextEditingController(
    text: widget.busy?.note ?? '',
  );
  late final String _initial = _snapshot();
  String? _endError;
  String? _noteError;
  bool _busy = false;
  bool _done = false;

  bool get _editing => widget.busy != null;
  String _snapshot() => '$_date|$_start|$_end|${_note.text}';
  bool get _dirty => !_done && _snapshot() != _initial;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _date,
      first: DeadlineRange.first(widget.today, existing: widget.busy?.date),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _pickStart() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _start,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = picked;
      _endError = null;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await ref.read(civilTimePickerProvider)(
      context,
      initial: _end % AppLimits.minutesPerDay,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _end = picked == 0 && _start > 0 ? AppLimits.minutesPerDay : picked;
      _endError = null;
    });
  }

  BusyTimeInput get _input => BusyTimeInput(
    date: _date,
    startMinute: _start,
    endMinute: _end,
    note: _note.text,
  );

  void _showIssues(Iterable<FieldIssue> issues) {
    String? end;
    String? note;
    for (final issue in issues) {
      final message = StudyTimesCopy.issueMessage(issue, day: _date.weekday);
      if (message == null) continue;
      if (issue.field == BusyTimeInput.noteField) {
        note ??= message;
      } else {
        end ??= message;
      }
    }
    setState(() {
      _endError = end;
      _noteError = note;
    });
  }

  Future<void> _save() async {
    final repo = ref.read(availabilityRepositoryProvider);
    setState(() => _busy = true);
    try {
      if (_editing) {
        await repo.updateBusyTime(widget.busy!.id, _input);
      } else {
        await repo.addBusyTime(_input);
      }
      if (!mounted) return;
      _finish(
        FormOutcome(
          _editing ? StudyTimesCopy.busySaved : StudyTimesCopy.busyAdded,
        ),
      );
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues);
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final b = widget.busy!;
    final ok = await showConfirmDialog(
      context,
      title: StudyTimesCopy.deleteBusyTimeTitle,
      message: StudyTimesCopy.deleteMessage(
        '${formatCivilDate(b.date)}, '
        '${formatMinuteRange(b.startMinute, b.endMinute)}',
      ),
      confirmLabel: StudyTimesCopy.deleteConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final token = await ref
          .read(availabilityRepositoryProvider)
          .deleteBusyTime(widget.busy!.id);
      if (!mounted) return;
      _finish(FormOutcome(token.description, undo: token));
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish(FormOutcome outcome) {
    _done = true;
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      hasChanges: _dirty,
      child: DetailScaffold(
        title: _editing
            ? StudyTimesCopy.editBusyTitle
            : StudyTimesCopy.addBusyTitle,
        actions: [
          BarTextButton(
            label: StudyTimesCopy.save,
            onPressed: _busy ? null : _save,
          ),
        ],
        body: FormPage(
          children: [
            FormSection(
              children: [
                PickerField(
                  label: StudyTimesCopy.date,
                  value: StudyTimesCopy.busyDate(_date, widget.today),
                  onTap: _pickDate,
                ),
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
                AdaptiveTextField(
                  label: StudyTimesCopy.note,
                  controller: _note,
                  errorText: _noteError,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() => _noteError = null),
                ),
              ],
            ),
            if (_editing)
              FormSection(
                children: [
                  InlineActionButton(
                    label: StudyTimesCopy.deleteBusyTime,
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
