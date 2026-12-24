import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../tasks/presentation/master_detail.dart' show TasksEmptyDetail;
import '../application/subject_providers.dart';
import '../domain/subject.dart';
import 'widgets/subject_color_picker.dart';

/// Copy and validation messages of the subject form.
abstract final class SubjectFormCopy {
  static const newTitle = 'New subject';
  static const editTitle = 'Edit subject';
  static const save = 'Save';
  static const nameLabel = 'Name';
  static const courseCodeLabel = 'Course code (optional)';
  static const nameRequired = 'Enter a name.';
  static String tooLong(int max) => 'Use $max characters or fewer.';
  static const added = 'Subject added';
  static const saved = 'Subject saved';

  static String? issueMessage(FieldIssue issue) => switch (issue) {
    FieldIssue(field: SubjectInput.nameField, kind: IssueKind.required) =>
      nameRequired,
    FieldIssue(field: SubjectInput.nameField, kind: IssueKind.tooLong) =>
      tooLong(issue.limit ?? AppLimits.subjectNameMax),
    FieldIssue(field: SubjectInput.courseCodeField, kind: IssueKind.tooLong) =>
      tooLong(issue.limit ?? AppLimits.courseCodeMax),
    _ => null,
  };
}

/// Create or edit a subject: name, course code and a color from the palette.
class SubjectFormScreen extends ConsumerWidget {
  const SubjectFormScreen({super.key, this.subjectId});

  /// The subject to edit, or null to create one.
  final String? subjectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = subjectId;
    if (id == null) {
      // A new subject starts with a color no other subject uses.
      return ref
          .watch(subjectSummariesProvider)
          .when(
            loading: () => const DetailScaffold(
              title: SubjectFormCopy.newTitle,
              body: DelayedProgress(),
            ),
            error: (error, _) => DetailScaffold(
              title: SubjectFormCopy.newTitle,
              body: ErrorState(
                error: error,
                goToToday: true,
                onRetry: () => ref.invalidate(subjectSummariesProvider),
              ),
            ),
            data: (summaries) => _SubjectFormBody(
              initialColor: nextColorIndex(
                summaries.map((s) => s.subject.colorIndex),
              ),
            ),
          );
    }
    // The subject is read once; the live list says when it has gone.
    final gone =
        ref
            .watch(subjectSummariesProvider)
            .value
            ?.every((s) => s.subject.id != id) ??
        false;
    return ref
        .watch(subjectProvider(id))
        .when(
          loading: () => const DetailScaffold(
            title: SubjectFormCopy.editTitle,
            body: DelayedProgress(),
          ),
          error: (error, _) => DetailScaffold(
            title: SubjectFormCopy.editTitle,
            body: ErrorState(
              error: error,
              goToToday: true,
              onRetry: () => ref.invalidate(subjectProvider(id)),
            ),
          ),
          data: (subject) => subject == null || gone
              ? PaneScope.of(context)
                    ? const CloseOwnPage(
                        close: true,
                        child: TasksEmptyDetail(subjects: true),
                      )
                    : DetailScaffold(
                        title: SubjectFormCopy.editTitle,
                        body: const ErrorState(error: NotFoundFailure()),
                      )
              : _SubjectFormBody(
                  subject: subject,
                  initialColor: subject.colorIndex,
                ),
        );
  }
}

class _SubjectFormBody extends ConsumerStatefulWidget {
  const _SubjectFormBody({this.subject, required this.initialColor});

  final Subject? subject;
  final int initialColor;

  @override
  ConsumerState<_SubjectFormBody> createState() => _SubjectFormBodyState();
}

class _SubjectFormBodyState extends ConsumerState<_SubjectFormBody> {
  late final TextEditingController _name = TextEditingController(
    text: widget.subject?.name ?? '',
  );
  late final TextEditingController _code = TextEditingController(
    text: widget.subject?.courseCode ?? '',
  );
  late int _color = widget.initialColor;
  String? _nameError;
  String? _codeError;
  bool _saving = false;
  bool _saved = false;

  /// What the form looked like when it opened; any difference is an unsaved
  /// change ("Discard changes?").
  late final String _initial = _snapshot();

  String _snapshot() => '${_name.text}\u0001${_code.text}\u0001$_color';

  bool get _dirty => !_saved && _snapshot() != _initial;

  bool get _editing => widget.subject != null;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  SubjectInput get _input => SubjectInput(
    name: _name.text,
    courseCode: _code.text,
    colorIndex: _color,
  );

  void _showIssues(List<FieldIssue> issues) {
    String? name;
    String? code;
    for (final issue in issues) {
      final message = SubjectFormCopy.issueMessage(issue);
      if (issue.field == SubjectInput.nameField) name ??= message;
      if (issue.field == SubjectInput.courseCodeField) code ??= message;
    }
    setState(() {
      _nameError = name;
      _codeError = code;
    });
  }

  Future<void> _save() async {
    final issues = _input.validate();
    if (issues.isNotEmpty) {
      _showIssues(issues);
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final margin = fabClearMargin(context);
    final repo = ref.read(subjectRepositoryProvider);
    try {
      if (_editing) {
        await repo.update(widget.subject!.id, _input);
      } else {
        await repo.create(_input);
      }
      if (!mounted) return;
      // Saved: leaving is not a loss, so no "Discard changes?".
      setState(() => _saved = true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _editing ? SubjectFormCopy.saved : SubjectFormCopy.added,
            ),
            margin: margin,
          ),
        );
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues);
    } on Object catch (error, stack) {
      // Everything entered stays on screen; the student can retry.
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CloseOwnPage(
      close: _saved,
      child: UnsavedChangesGuard(
        hasChanges: _dirty,
        child: DetailScaffold(
          title: _editing
              ? SubjectFormCopy.editTitle
              : SubjectFormCopy.newTitle,
          actions: [
            BarTextButton(
              label: SubjectFormCopy.save,
              onPressed: _saving ? null : _save,
            ),
          ],
          body: FormPage(
            children: [
              FormSection(
                children: [
                  AdaptiveTextField(
                    label: SubjectFormCopy.nameLabel,
                    controller: _name,
                    autofocus: !_editing,
                    errorText: _nameError,
                    onChanged: (_) => setState(() => _nameError = null),
                  ),
                  AdaptiveTextField(
                    label: SubjectFormCopy.courseCodeLabel,
                    controller: _code,
                    errorText: _codeError,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() => _codeError = null),
                    onSubmitted: (_) => _save(),
                  ),
                ],
              ),
              FormSection(
                children: [
                  SubjectColorPicker(
                    selected: _color,
                    onChanged: (value) => setState(() => _color = value),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
