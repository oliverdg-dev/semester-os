import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/failure_feedback.dart';
import '../../application/insights_providers.dart';
import '../../domain/insights_figures.dart';
import '../insights_copy.dart';

/// Today's one secondary card (UX_FLOWS §3, §8): the weekly review on the
/// first day of the week. Takes no room otherwise. After "Dismiss" a line
/// stays where the card was, so focus and the screen reader have a place to
/// go.
class WeeklyReviewCard extends ConsumerStatefulWidget {
  const WeeklyReviewCard({super.key, this.topGap = Space.xl});

  /// Space above, taken only while there is something to show.
  final double topGap;

  @override
  ConsumerState<WeeklyReviewCard> createState() => _WeeklyReviewCardState();
}

class _WeeklyReviewCardState extends ConsumerState<WeeklyReviewCard> {
  final _noteFocus = FocusNode(
    debugLabel: 'weekly review dismissed',
    // Focused after "Dismiss", never a Tab stop.
    skipTraversal: true,
  );

  bool _busy = false;

  @override
  void dispose() {
    _noteFocus.dispose();
    super.dispose();
  }

  Future<void> _dismiss(CivilDate today) async {
    // Two taps in one frame: the button is not yet disabled.
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(hideReviewProvider)(today);
      if (!mounted) return;
      ref.read(reviewDismissedOnProvider.notifier).set(today);
      // Android reads the live region; iOS needs telling.
      if (isCupertinoPlatform(Theme.of(context).platform)) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            ReviewCopy.dismissed,
            Directionality.of(context),
          ),
        );
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _noteFocus.requestFocus();
      });
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final review = ref.watch(todayReviewProvider);
    if (review != null) return _card(context, theme, review);
    final today = ref
        .watch(weeklyReviewProvider)
        .value
        ?.lastSevenDays
        .days
        .last
        .date;
    final dismissedOn = ref.watch(reviewDismissedOnProvider);
    // The line is for that day only.
    if (dismissedOn == null || dismissedOn != today) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(top: widget.topGap),
      child: Focus(
        focusNode: _noteFocus,
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            ReviewCopy.dismissed,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, ThemeData theme, WeeklyReview review) =>
      Padding(
        padding: EdgeInsets.only(top: widget.topGap),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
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
                      ReviewCopy.title,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    ReviewCopy.card(review),
                    semanticsLabel: spokenDurations(ReviewCopy.card(review)),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: Space.md),
                  Wrap(
                    spacing: Space.lg,
                    runSpacing: Space.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppButton.secondary(
                        label: ReviewCopy.open,
                        onPressed: () =>
                            context.pushNamed(Routes.todayWeeklyReview),
                      ),
                      AppButton.text(
                        label: ReviewCopy.dismiss,
                        flush: false,
                        onPressed: _busy
                            ? null
                            : () =>
                                  _dismiss(review.lastSevenDays.days.last.date),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
