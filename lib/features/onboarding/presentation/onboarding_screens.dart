import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../availability/presentation/study_times_copy.dart';
import '../../availability/presentation/study_times_screen.dart';
import '../../backup/presentation/backup_import_flow.dart';
import '../../settings/application/settings_providers.dart';
import '../application/onboarding_providers.dart';
import '../domain/onboarding.dart';
import 'onboarding_copy.dart';
import 'onboarding_widgets.dart';

/// Runs one step's write once at a time and keeps its failure on the page.
/// While [busy] the primary button is disabled and a second tap does nothing.
mixin _Step<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? failure;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      await action();
    } on Object catch (error, stack) {
      if (mounted) setState(() => failure = failureMessage(ref, error, stack));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Onboarding is over: the router moves on to Today.
  void leave() {
    // A theme previewed and then abandoned (Back, then Skip) must not stay.
    ref.read(themePreviewProvider.notifier).set(null);
    ref.read(onboardingGateProvider).value?.release();
  }
}

/// Step 1: the welcome moment. "Get started" records that onboarding began;
/// "Skip for now" writes the default study times and goes to Today; "I have a
/// backup" imports one (which finishes setup). It has no bar title: the
/// headline names the page.
class OnboardingWelcomeScreen extends ConsumerStatefulWidget {
  const OnboardingWelcomeScreen({super.key});

  @override
  ConsumerState<OnboardingWelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<OnboardingWelcomeScreen>
    with _Step, BackupImport {
  /// Apart from [busy]: a picker that never answers must not block setup.
  bool _importing = false;

  Future<void> _import() async {
    if (_importing || busy) return;
    setState(() {
      _importing = true;
      failure = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final problem = await importBackup(finishSetup: true);
    if (mounted) setState(() => _importing = false);
    await showOutcome(messenger, problem);
  }

  @override
  Widget build(BuildContext context) => OnboardingPage(
    children: [
      const OnboardingIntro(
        headline: OnboardingCopy.welcomeHeadline,
        step: 1,
        body: OnboardingCopy.welcomeBody,
        namesRoute: true,
      ),
      OnboardingActions(
        primaryLabel: OnboardingCopy.getStarted,
        onPrimary: busy
            ? null
            : () => run(() async {
                await ref.read(onboardingRepositoryProvider).begin();
                if (context.mounted) {
                  await context.pushNamed(Routes.onboardingStudyTimes);
                }
              }),
        secondaryLabel: OnboardingCopy.skip,
        onSecondary: busy
            ? null
            : () => run(() async {
                await ref.read(onboardingRepositoryProvider).skip();
                leave();
              }),
        tertiaryLabel: OnboardingCopy.haveBackup,
        onTertiary: busy || _importing ? null : _import,
        failure: failure,
      ),
    ],
  );
}

/// Step 2: study times. Presets add up (weekday evenings and weekends can both
/// be on); "Custom times" opens the study times editor.
class OnboardingStudyTimesScreen extends ConsumerStatefulWidget {
  const OnboardingStudyTimesScreen({super.key});

  @override
  ConsumerState<OnboardingStudyTimesScreen> createState() =>
      _StudyTimesStepState();
}

class _StudyTimesStepState extends ConsumerState<OnboardingStudyTimesScreen>
    with _Step {
  static String _days(StudyPreset p) => switch (p) {
    StudyPreset.weekdayEvenings => OnboardingCopy.weekdayEveningsDays,
    StudyPreset.weekends => OnboardingCopy.weekendsDays,
  };

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(onboardingDraftProvider);
    final notifier = ref.read(onboardingDraftProvider.notifier);
    return OnboardingPage(
      title: OnboardingCopy.studyTimesTitle,
      children: [
        const OnboardingIntro(
          headline: OnboardingCopy.studyTimesHeadline,
          step: 2,
          body: OnboardingCopy.studyTimesBody,
        ),
        FormSection(
          header: OnboardingCopy.presetsHeader,
          footer: OnboardingCopy.presetsFooter,
          children: [
            for (final preset in StudyPreset.values)
              CheckRow(
                label: preset.label,
                subtitle: _days(preset),
                checked: draft.presets.contains(preset),
                onChanged: (_) => notifier.togglePreset(preset),
              ),
          ],
        ),
        FormSection(
          footer: OnboardingCopy.customFooter,
          children: [
            InlineActionButton(
              label: OnboardingCopy.custom,
              icon: Icons.edit_calendar_outlined,
              iosIcon: CupertinoIcons.calendar_badge_plus,
              onPressed: busy
                  ? null
                  : () {
                      // The editor writes by itself; a preset ticked before
                      // must not write over it afterwards.
                      notifier.clearPresets();
                      context.pushNamed(Routes.onboardingCustom);
                    },
            ),
          ],
        ),
        OnboardingActions(
          primaryLabel: OnboardingCopy.continueLabel,
          onPrimary: busy
              ? null
              : () => run(() async {
                  await ref
                      .read(onboardingRepositoryProvider)
                      .applyPresets(draft.presets);
                  if (context.mounted) {
                    await context.pushNamed(Routes.onboardingRhythm);
                  }
                }),
          failure: failure,
        ),
      ],
    );
  }
}

/// Step 2, custom: the study times editor of Settings, with Continue under it.
class OnboardingCustomTimesScreen extends StatelessWidget {
  const OnboardingCustomTimesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // The gutter the form page gives the other steps; on iOS the actions take
    // it themselves.
    final side = isCupertinoPlatform(Theme.of(context).platform)
        ? 0.0
        : pageGutter(context);
    return DetailScaffold(
      title: StudyTimesCopy.title,
      body: const StudyTimesEditor(goToToday: false),
      bottomBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, 0, side, Space.lg),
          child: OnboardingActions(
            primaryLabel: OnboardingCopy.continueLabel,
            onPrimary: () => context.pushNamed(Routes.onboardingRhythm),
            step: 2,
          ),
        ),
      ),
    );
  }
}

/// Step 3: session length and break.
class OnboardingRhythmScreen extends ConsumerWidget {
  const OnboardingRhythmScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(onboardingDraftProvider).choices;
    final notifier = ref.read(onboardingDraftProvider.notifier);
    return OnboardingPage(
      title: OnboardingCopy.rhythmTitle,
      children: [
        const OnboardingIntro(
          headline: OnboardingCopy.rhythmHeadline,
          step: 3,
          body: OnboardingCopy.rhythmBody,
        ),
        MinutesChoice(
          header: OnboardingCopy.sessionHeader,
          options: OnboardingChoices.sessionMinutes,
          selected: choices.preferredSessionMinutes,
          onChanged: notifier.setSession,
        ),
        MinutesChoice(
          header: OnboardingCopy.breakHeader,
          options: OnboardingChoices.breakMinutes,
          selected: choices.breakMinutes,
          onChanged: notifier.setBreak,
        ),
        OnboardingActions(
          primaryLabel: OnboardingCopy.continueLabel,
          onPrimary: () => context.pushNamed(Routes.onboardingLimits),
        ),
      ],
    );
  }
}

/// Step 4: daily limit and theme. Continue saves every choice and the
/// finished mark in one write, then goes to Today, where quick add opens (the
/// last step: "Add your first deadline").
class OnboardingLimitsScreen extends ConsumerStatefulWidget {
  const OnboardingLimitsScreen({super.key});

  @override
  ConsumerState<OnboardingLimitsScreen> createState() => _LimitsState();
}

class _LimitsState extends ConsumerState<OnboardingLimitsScreen> with _Step {
  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(onboardingDraftProvider);
    final notifier = ref.read(onboardingDraftProvider.notifier);
    return OnboardingPage(
      title: OnboardingCopy.limitsTitle,
      children: [
        const OnboardingIntro(
          headline: OnboardingCopy.limitsHeadline,
          step: 4,
          body: OnboardingCopy.limitsBody,
        ),
        MinutesChoice(
          header: OnboardingCopy.limitHeader,
          options: OnboardingChoices.dailyLimitMinutes,
          selected: draft.choices.dailyLimitMinutes,
          onChanged: notifier.setDailyLimit,
        ),
        ThemeChoice(selected: draft.theme, onChanged: notifier.setTheme),
        OnboardingActions(
          primaryLabel: OnboardingCopy.continueLabel,
          onPrimary: busy
              ? null
              : () => run(() async {
                  await ref
                      .read(onboardingRepositoryProvider)
                      .finish(draft.choices, draft.theme);
                  // Saved: the stored theme takes over from the preview.
                  ref.read(themePreviewProvider.notifier).set(null);
                  ref.read(quickAddAfterOnboardingProvider.notifier).set(true);
                  leave();
                }),
          failure: failure,
        ),
      ],
    );
  }
}
