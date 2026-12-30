import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/adaptive_segmented.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/window_controls.dart';
import '../domain/onboarding.dart';
import 'onboarding_copy.dart';

bool _ios(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform);

/// Side padding of loose content (text, buttons): on iOS the sections carry
/// their own margins, so loose content takes the gutter; on Android the form
/// page already pads every child.
EdgeInsetsGeometry _loose(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: _ios(context) ? pageGutter(context) : 0);

/// A headline and one sentence, the way each step opens.
class OnboardingIntro extends StatelessWidget {
  const OnboardingIntro({
    super.key,
    required this.headline,
    this.body,
    required this.step,
    this.namesRoute = false,
  });

  final bool namesRoute;
  final String headline;
  final String? body;
  final int step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: _loose(context).add(const EdgeInsets.only(top: Space.sm)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            // With no bar title, the headline also names the route.
            namesRoute: namesRoute ? true : null,
            child: Text(headline, style: theme.textTheme.headlineSmall),
          ),
          if (body != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              body!,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: Space.sm),
          OnboardingStep(step),
        ],
      ),
    );
  }
}

/// One step's page: the navigation bar (Back on iOS and Android, from the
/// route) and the scrolling form content.
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key, this.title, required this.children});

  /// Null for the first page, which has no bar.
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (title case final title?) {
      return DetailScaffold(
        title: title,
        body: FormPage(children: children),
      );
    }
    // What the bar did besides: the status bar's icons, and room under an
    // iPad's window controls. FormPage keeps clear of the system insets.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: Padding(
          padding: EdgeInsets.only(
            top: windowControlsInset(context) > 0
                ? Space.windowControlsBottom
                : 0,
          ),
          child: FormPage(children: children),
        ),
      ),
    );
  }
}

/// The buttons at the end of a step: the one primary action, an optional text
/// action and, above them, the message of a failed write (kept on the page
/// with the student's choices, so they can try again).
class OnboardingActions extends StatelessWidget {
  const OnboardingActions({
    super.key,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.failure,
    this.step,
    this.tertiaryLabel,
    this.onTertiary,
  });

  /// A second text action, under the first.
  final String? tertiaryLabel;
  final VoidCallback? onTertiary;

  /// Said above the buttons, for a page with no [OnboardingIntro].
  final int? step;

  final String primaryLabel;

  /// Null while a write runs: the button is disabled, so a second tap writes
  /// nothing.
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final String? failure;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _loose(context).add(const EdgeInsets.only(top: Space.lg)),
      // Buttons as wide as a tablet's column are hard to read as buttons.
      child: Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Space.timerMaxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (step != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: OnboardingStep(step!),
                ),
              if (failure != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: FieldError(message: failure!),
                ),
              AppButton.filled(
                label: primaryLabel,
                onPressed: onPrimary,
                expand: true,
              ),
              if (secondaryLabel != null) ...[
                const SizedBox(height: Space.sm),
                AppButton.text(
                  label: secondaryLabel!,
                  onPressed: onSecondary,
                  expand: true,
                  flush: false,
                ),
              ],
              if (tertiaryLabel != null)
                AppButton.text(
                  label: tertiaryLabel!,
                  onPressed: onTertiary,
                  expand: true,
                  flush: false,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Step 2 of 4", as words so it is seen and spoken alike.
class OnboardingStep extends StatelessWidget {
  const OnboardingStep(this.step, {super.key});

  final int step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      OnboardingCopy.step(step),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// A length of time chosen from a few [options], as onboarding and Settings
/// show it. A [selected] or [stored] value outside them gets its own segment,
/// so what is saved reads truthfully and can be chosen again.
class MinutesChoice extends StatelessWidget {
  const MinutesChoice({
    super.key,
    required this.header,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.stored,
    this.footer,
  });

  final String header;
  final List<int> options;
  final int selected;
  final int? stored;
  final String? footer;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final values = {...options, selected, ?stored}.toList()..sort();
    return FormSection(
      header: header,
      footer: footer,
      children: [
        FormBlock(
          child: AdaptiveSegmentedControl<int>(
            semanticLabel: header,
            selected: selected,
            onChanged: onChanged,
            segments: [for (final m in values) (m, formatMinutes(m))],
          ),
        ),
      ],
    );
  }
}

/// The System, Light and Dark choice.
class ThemeChoice extends StatelessWidget {
  const ThemeChoice({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final ThemePreference selected;
  final ValueChanged<ThemePreference> onChanged;

  @override
  Widget build(BuildContext context) => FormSection(
    header: OnboardingCopy.themeHeader,
    children: [
      FormBlock(
        child: AdaptiveSegmentedControl(
          semanticLabel: OnboardingCopy.themeHeader,
          selected: selected,
          onChanged: onChanged,
          segments: [
            for (final t in OnboardingChoices.themes)
              (t, OnboardingCopy.theme(t)),
          ],
        ),
      ),
    ],
  );
}

/// A row that switches on and off with a check: a preset. A checkbox row on
/// Android, a grouped row with a check mark on iOS; the whole row is the tap
/// target and is read as "label, subtitle, checked".
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.label,
    required this.subtitle,
    required this.checked,
    required this.onChanged,
  });

  final String label;
  final String subtitle;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (!_ios(context)) {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label),
        subtitle: Text(subtitle),
        value: checked,
        onChanged: (v) => onChanged(v ?? false),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final text = context.appText;
    return Semantics(
      container: true,
      enabled: true,
      label: '$label, $subtitle',
      checked: checked,
      onTap: () => onChanged(!checked),
      excludeSemantics: true,
      child: GroupedRow.content(
        onTap: () => onChanged(!checked),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: Space.iosMinTarget - 2 * Space.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: text.iosBody.copyWith(color: scheme.onSurface),
                    ),
                    Text(subtitle, style: text.iosCaption),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              // Always laid out, so the row does not change width.
              Opacity(
                opacity: checked ? 1 : 0,
                child: Icon(
                  CupertinoIcons.check_mark,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
