import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../application/onboarding_providers.dart';
import '../domain/onboarding.dart';
import 'onboarding_copy.dart';

/// After "Skip for now" (UX_FLOWS §2): a note on Today that study times are
/// set to Monday to Friday 18:00 to 21:00, with an "Edit study times" link. It
/// shows while onboarding was skipped and no study time was written since;
/// using the link, or any study-time write anywhere, ends it for good.
class EditStudyTimesLink extends ConsumerWidget {
  const EditStudyTimesLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(onboardingMarkProvider).value != OnboardingMark.skipped) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    void open() {
      context.pushNamed<void>(Routes.studyTimesHere(context));
      ref.read(onboardingRepositoryProvider).acknowledgeSkip().catchError((
        Object error,
        StackTrace stack,
      ) {
        if (context.mounted) reportFailure(context, ref, error, stack);
      });
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            OnboardingCopy.skippedNote,
            semanticsLabel: spokenText(OnboardingCopy.skippedNote),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (ios)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(Space.iosMinTarget, Space.iosMinTarget),
              onPressed: open,
              child: const Text(
                OnboardingCopy.editStudyTimes,
                style: TextStyle(fontFamily: kIosSystemFontFamily),
              ),
            )
          else
            TextButton(
              onPressed: open,
              child: const Text(OnboardingCopy.editStudyTimes),
            ),
        ],
      ),
    );
  }
}
