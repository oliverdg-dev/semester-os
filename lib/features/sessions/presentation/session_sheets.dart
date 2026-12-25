import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/config/app_limits.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/keyboard_focus.dart';
import '../../../core/widgets/window_controls.dart';
import 'session_copy.dart';

// The Complete and Skip sheets and the long-session dialog (UX_FLOWS §7). Each
// takes a callback that does the write, so a failure shows its coded message
// inside the sheet and everything typed stays.

/// Whole minutes in `[lo, AppLimits.actualMinutesMax]` from [text], or null.
int? parseMinutes(String text, {int lo = 0}) {
  final value = int.tryParse(text.trim());
  if (value == null || value < lo || value > AppLimits.actualMinutesMax) {
    return null;
  }
  return value;
}

bool _ios(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform);

/// Shows a sheet (a Cupertino sheet on iOS, a modal bottom sheet on Android,
/// above the whole shell) that resolves true once its action succeeded.
Future<bool> _showSheet(BuildContext context, WidgetBuilder builder) async {
  final result = _ios(context)
      ? await showCupertinoSheet<bool>(
          context: context,
          scrollableBuilder: (context, _) => builder(context),
        )
      : await showModalBottomSheet<bool>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          constraints: const BoxConstraints(maxWidth: Space.sheetMaxWidth),
          builder: builder,
        );
  return result ?? false;
}

/// "How long did you study?" with the minutes prefilled; [onSave] records
/// them. Resolves true when saved.
Future<bool> showCompleteSheet(
  BuildContext context, {
  String? taskTitle,
  required int prefillMinutes,
  required Future<void> Function(int minutes) onSave,
}) => _showSheet(
  context,
  (_) => _MinutesSheet(
    title: SessionCopy.completeTitle,
    taskTitle: taskTitle,
    saveLabel: SessionCopy.save,
    prefillMinutes: prefillMinutes,
    lo: 0,
    onSave: onSave,
  ),
);

/// "Skip this session?" with "Didn't start" or "Studied some: __ min".
/// [studiedPrefill] is what the session already ran (0 when it did not).
/// Resolves true when saved.
Future<bool> showSkipSheet(
  BuildContext context, {
  String? taskTitle,
  required int studiedPrefill,
  required Future<void> Function(int studiedMinutes) onSave,
}) => _showSheet(
  context,
  (_) => _MinutesSheet(
    title: SessionCopy.skipTitle,
    taskTitle: taskTitle,
    saveLabel: SessionCopy.skipAction,
    prefillMinutes: studiedPrefill,
    lo: 1,
    choice: true,
    onSave: onSave,
  ),
);

/// The shared sheet: a title, an optional "Didn't start / Studied some"
/// choice, a minutes field, and Cancel / Save.
class _MinutesSheet extends ConsumerStatefulWidget {
  const _MinutesSheet({
    required this.title,
    required this.saveLabel,
    required this.prefillMinutes,
    required this.lo,
    required this.onSave,
    this.taskTitle,
    this.choice = false,
  });

  final String title;

  /// The task the sheet is about; long titles wrap.
  final String? taskTitle;
  final String saveLabel;
  final int prefillMinutes;

  /// Lowest minutes the field accepts (0 for Complete, 1 for "Studied some").
  final int lo;
  final bool choice;
  final Future<void> Function(int minutes) onSave;

  @override
  ConsumerState<_MinutesSheet> createState() => _MinutesSheetState();
}

class _MinutesSheetState extends ConsumerState<_MinutesSheet> {
  late final TextEditingController _minutes = TextEditingController(
    text: widget.choice && widget.prefillMinutes < 1
        ? ''
        : '${widget.prefillMinutes}',
  );

  /// Skip only: "Studied some" is chosen (the default once time was studied).
  late bool _studiedSome = widget.prefillMinutes >= 1;
  String? _error;
  String? _failure;
  bool _saving = false;

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  bool get _asksMinutes => !widget.choice || _studiedSome;

  Future<void> _save() async {
    if (_saving) return;
    var minutes = 0;
    if (_asksMinutes) {
      final parsed = parseMinutes(_minutes.text, lo: widget.lo);
      if (parsed == null) {
        setState(() => _error = SessionCopy.minutesRange(widget.lo));
        return;
      }
      minutes = parsed;
    }
    setState(() {
      _saving = true;
      _error = null;
      _failure = null;
    });
    try {
      await widget.onSave(minutes);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error, stack) {
      // Nothing was saved: the sheet stays with what the student typed.
      if (mounted) {
        setState(() => _failure = failureMessage(ref, error, stack));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() => Navigator.of(context).pop(false);

  /// The heading, in the body on both platforms: inside the 44 pt bar it
  /// wrapped on a narrow phone.
  Widget _heading() => Semantics(
    header: true,
    // Android's bottom sheet names its own route; the Cupertino one does not.
    namesRoute: _ios(context) ? true : null,
    child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
  );

  List<Widget> _sections() => [
    if (widget.taskTitle != null)
      Padding(
        padding: _ios(context)
            ? const EdgeInsets.symmetric(horizontal: Space.lg)
            : EdgeInsets.zero,
        child: Text(
          widget.taskTitle!,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    if (widget.choice)
      FormSection(
        children: [
          FormBlock(
            child: _ChoiceRow(
              label: SessionCopy.didntStart,
              selected: !_studiedSome,
              onTap: () => setState(() {
                _studiedSome = false;
                _error = null;
              }),
            ),
          ),
          FormBlock(
            child: _ChoiceRow(
              label: SessionCopy.studiedSome,
              selected: _studiedSome,
              onTap: () => setState(() => _studiedSome = true),
            ),
          ),
        ],
      ),
    if (_asksMinutes)
      FormSection(
        children: [
          AdaptiveTextField(
            label: SessionCopy.minutesLabel,
            controller: _minutes,
            inline: true,
            unit: SessionCopy.minutesUnit,
            unitSpoken: SessionCopy.minutesUnitSpoken,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.none,
            errorText: _error,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
          ),
          if (_failure != null)
            FormBlock(child: FieldError(message: _failure!)),
        ],
      ),
    if (!_asksMinutes && _failure != null)
      FormSection(
        children: [FormBlock(child: FieldError(message: _failure!))],
      ),
  ];

  @override
  Widget build(BuildContext context) =>
      EscapeCancels(onCancel: _saving ? null : _cancel, child: _sheet(context));

  Widget _sheet(BuildContext context) {
    final sections = _sections();
    if (_ios(context)) {
      return Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: Scaffold(
          appBar: CupertinoNavigationBar(
            automaticallyImplyLeading: false,
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            leading: Padding(
              padding: EdgeInsets.only(
                left: windowControlsInset(context, sheet: true),
              ),
              child: BarTextButton(
                label: SessionCopy.cancel,
                onPressed: _saving ? null : _cancel,
              ),
            ),
            trailing: BarTextButton(
              label: widget.saveLabel,
              onPressed: _saving ? null : _save,
            ),
          ),
          body: FormPage(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.lg,
                  Space.lg,
                  Space.sm,
                ),
                child: _heading(),
              ),
              ...sections,
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.sm,
                  Space.lg,
                  Space.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _heading(),
                    for (final section in sections) ...[
                      const SizedBox(height: Space.lg),
                      section,
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.lg,
                Space.lg,
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  TextButton(
                    onPressed: _saving ? null : _cancel,
                    child: const Text(SessionCopy.cancel),
                  ),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(widget.saveLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of two exclusive options, as a row at least 44 pt / 48 dp tall.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = _ios(context);
    final scheme = Theme.of(context).colorScheme;
    final icon = selected
        ? (ios
              ? CupertinoIcons.checkmark_circle_fill
              : Icons.radio_button_checked)
        : (ios ? CupertinoIcons.circle : Icons.radio_button_unchecked);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      // Its own ink surface: the grouped section's fill would hide the
      // keyboard focus highlight.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radii.block),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: ios ? Space.iosMinTarget : Space.minTarget,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    label,
                    style: ios
                        ? context.appText.iosBody
                        : Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Still studying {task}?" (UX_FLOWS §7): the session has run for more than
/// its planned time plus an hour, so the minutes are confirmed before they are
/// recorded. Resolves to the minutes (prefilled with the planned duration), or
/// null for "Keep studying".
Future<int?> showLongSessionDialog(
  BuildContext context, {
  required String? taskTitle,
  required String openFor,
  required int prefillMinutes,
}) => _ios(context)
    ? showCupertinoDialog<int>(
        context: context,
        builder: (_) => _LongSessionDialog(
          taskTitle: taskTitle,
          openFor: openFor,
          prefillMinutes: prefillMinutes,
        ),
      )
    : showDialog<int>(
        context: context,
        builder: (_) => _LongSessionDialog(
          taskTitle: taskTitle,
          openFor: openFor,
          prefillMinutes: prefillMinutes,
        ),
      );

class _LongSessionDialog extends StatefulWidget {
  const _LongSessionDialog({
    required this.taskTitle,
    required this.openFor,
    required this.prefillMinutes,
  });

  final String? taskTitle;
  final String openFor;
  final int prefillMinutes;

  @override
  State<_LongSessionDialog> createState() => _LongSessionDialogState();
}

class _LongSessionDialogState extends State<_LongSessionDialog> {
  late final TextEditingController _minutes = TextEditingController(
    text: '${widget.prefillMinutes}',
  );
  String? _error;

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  void _save() {
    final value = parseMinutes(_minutes.text);
    if (value == null) {
      setState(() => _error = SessionCopy.minutesRange(0));
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final ios = _ios(context);
    final title = SessionCopy.stillStudying(widget.taskTitle);
    final body = SessionCopy.longSessionBody(widget.openFor);
    final field = Semantics(
      label: '${SessionCopy.minutesLabel}, ${SessionCopy.minutesUnitSpoken}',
      textField: true,
      child: ios
          ? CupertinoTextField(
              controller: _minutes,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              suffix: const Padding(
                padding: EdgeInsets.only(right: Space.sm),
                child: Text(SessionCopy.minutesUnit),
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(),
            )
          : TextField(
              controller: _minutes,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: SessionCopy.minutesLabel,
                suffixText: SessionCopy.minutesUnit,
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(),
            ),
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // App words only: the task's name is in the title.
        Text(body, semanticsLabel: spokenDurations(body)),
        const SizedBox(height: Space.md),
        field,
        if (_error != null) FieldError(message: _error!),
      ],
    );
    if (ios) {
      return AdaptiveAlert(
        title: Text(title),
        content: content,
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(SessionCopy.keepStudying),
          ),
          // No default action: the dialog opens by itself and Save has no
          // Undo, so one Enter must not save.
          CupertinoDialogAction(
            onPressed: _save,
            child: const Text(SessionCopy.save),
          ),
        ],
      );
    }
    return AlertDialog(
      title: Text(title),
      content: content,
      scrollable: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(SessionCopy.keepStudying),
        ),
        FilledButton(onPressed: _save, child: const Text(SessionCopy.save)),
      ],
    );
  }
}
