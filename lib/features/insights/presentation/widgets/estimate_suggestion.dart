import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/failure_feedback.dart';
import '../../../settings/application/settings_providers.dart';
import '../../../tasks/application/task_providers.dart';
import '../../application/insights_providers.dart';
import '../../domain/estimate_calibration.dart';
import '../insights_copy.dart';

/// The estimate suggestion, one at a time (UX_FLOWS §9), and what became of
/// the last answer. Stays mounted with nothing to show, so that line has a
/// place to stand when the question leaves.
class EstimateSuggestionSlot extends ConsumerStatefulWidget {
  const EstimateSuggestionSlot({super.key});

  @override
  ConsumerState<EstimateSuggestionSlot> createState() => _SlotState();
}

class _SlotState extends ConsumerState<EstimateSuggestionSlot> {
  final _noteFocus = FocusNode(
    debugLabel: 'estimate answer',
    // Focused after an answer, never a Tab stop.
    skipTraversal: true,
  );

  /// The question being answered; it stays put until the write is done.
  CalibrationSuggestion? _answering;

  /// Answered, but the streams may not have said so yet.
  TaskType? _answered;

  String? _note;

  /// The type [_note] is an answer about, while it can go out of date.
  TaskType? _noteType;
  (TaskType, String)? _error;

  @override
  void dispose() {
    _noteFocus.dispose();
    super.dispose();
  }

  Future<void> _answer(
    CalibrationSuggestion shown,
    Future<String?> Function() write,
  ) async {
    // Two taps in one frame: the buttons are not yet disabled.
    if (_answering != null) return;
    setState(() {
      _answering = shown;
      _note = null;
      _noteType = null;
      _error = null;
    });
    try {
      final note = await write();
      if (!mounted) return;
      setState(() {
        _answering = null;
        _note = note;
        _noteType = _answered;
      });
      if (note != null) _say(note);
    } on Object catch (error, stack) {
      if (!mounted) return;
      final message = failureMessage(ref, error, stack);
      setState(() {
        _answering = null;
        _error = (shown.type, message);
      });
      _say(message);
    }
  }

  void _say(String words) {
    // Android reads the live region; iOS needs telling.
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        spokenDurations(words),
        Directionality.of(context),
      );
    }
    if (_error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _noteFocus.requestFocus();
      });
    }
  }

  Future<void> _use(CalibrationSuggestion shown) => _answer(shown, () async {
    final saved = await ref.read(calibrationRepositoryProvider).apply(shown);
    if (!mounted) return null;
    if (saved) {
      _answered = shown.type;
      return InsightsCopy.applied(shown);
    }
    // Nothing was written; the card follows the streams to the number now.
    return InsightsCopy.stale;
  });

  Future<void> _dismiss(CalibrationSuggestion shown) =>
      _answer(shown, () async {
        await ref.read(calibrationRepositoryProvider).dismiss(shown);
        _answered = shown.type;
        return InsightsCopy.dismissed(shown.type);
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggestions = ref.watch(calibrationSuggestionsProvider);
    if (suggestions.hasError) return _failed(theme, suggestions.error!);
    final list = suggestions.value ?? const <CalibrationSuggestion>[];
    if (!list.any((s) => s.type == _answered)) _answered = null;
    // Asked again: the last answer no longer holds.
    if (_answered == null && list.any((s) => s.type == _noteType)) {
      _note = null;
      _noteType = null;
    }
    final shown =
        _answering ?? list.where((s) => s.type != _answered).firstOrNull;
    final note = _note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          Focus(
            focusNode: _noteFocus,
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: Space.md),
                child: Text(
                  note,
                  semanticsLabel: spokenDurations(note),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
          ),
        if (shown != null) _question(context, shown),
      ],
    );
  }

  Widget _question(BuildContext context, CalibrationSuggestion s) {
    final theme = Theme.of(context);
    final busy = _answering != null;
    final error = _error;
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: const BorderRadius.all(Radii.block),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  InsightsCopy.suggestion(s),
                  semanticsLabel: spokenDurations(InsightsCopy.suggestion(s)),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                InsightsCopy.current(s),
                semanticsLabel: spokenDurations(InsightsCopy.current(s)),
                style: theme.textTheme.bodySmall,
              ),
              if (error != null && error.$1 == s.type)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      error.$2,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: context.semantic.capacity,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.lg,
                runSpacing: Space.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppButton.filled(
                    label: InsightsCopy.use(s.suggestedMinutes),
                    semanticLabel: spokenDurations(
                      InsightsCopy.use(s.suggestedMinutes),
                    ),
                    busy: busy,
                    onPressed: busy ? null : () => _use(s),
                  ),
                  AppButton.text(
                    label: InsightsCopy.notNow,
                    flush: false,
                    onPressed: busy ? null : () => _dismiss(s),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _failed(ThemeData theme, Object error) {
    final failure = error is Failure ? error : const UnexpectedFailure();
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${InsightsCopy.suggestionsFailed} (${failure.code})',
            style: theme.textTheme.bodyMedium,
          ),
          AppButton.text(
            label: InsightsCopy.retry,
            onPressed: () {
              ref
                ..invalidate(taskListProvider)
                ..invalidate(planningDefaultsProvider)
                ..invalidate(calibrationStatesProvider);
            },
          ),
        ],
      ),
    );
  }
}
