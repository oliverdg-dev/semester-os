import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_info.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../../availability/presentation/study_times_copy.dart';
import '../../onboarding/presentation/onboarding_widgets.dart';
import '../application/settings_providers.dart';
import 'planning_defaults_screen.dart';

/// Settings. Planning defaults, Study times, Theme and About & diagnostics so
/// far; reminders and backup arrive with their phases.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  /// Saved at once; the app follows the stored value. A failed write leaves it
  /// as it was and says so.
  static Future<void> _setTheme(
    BuildContext context,
    WidgetRef ref,
    ThemePreference theme,
  ) async {
    try {
      await ref.read(settingsRepositoryProvider).saveTheme(theme);
    } on Object catch (error, stack) {
      if (context.mounted) reportFailure(context, ref, error, stack);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themePreferenceProvider).value;
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    return DetailScaffold(
      title: 'Settings',
      body: _SettingsColumn(
        children: [
          SettingsSection(
            tiles: [
              SettingsTile(
                title: PlanningDefaultsCopy.title,
                subtitle: PlanningDefaultsCopy.subtitle,
                icon: Icons.tune,
                iosIcon: CupertinoIcons.slider_horizontal_3,
                onTap: () =>
                    context.pushNamed(Routes.planningDefaultsHere(context)),
              ),
              SettingsTile(
                title: StudyTimesCopy.title,
                subtitle: StudyTimesCopy.settingsSubtitle,
                icon: Icons.schedule,
                iosIcon: CupertinoIcons.clock,
                onTap: () => context.pushNamed(Routes.studyTimesHere(context)),
              ),
            ],
          ),
          // Only once read: a default shown while loading could be a lie.
          if (theme != null)
            Padding(
              padding: ios
                  ? EdgeInsets.zero
                  : EdgeInsets.fromLTRB(
                      pageGutter(context),
                      Space.lg,
                      pageGutter(context),
                      Space.lg,
                    ),
              child: ThemeChoice(
                selected: theme,
                onChanged: (t) => _setTheme(context, ref, t),
              ),
            ),
          SettingsSection(
            tiles: [
              SettingsTile(
                title: 'About & diagnostics',
                subtitle: 'Version, data format and recent error codes',
                icon: Icons.info_outline,
                iosIcon: CupertinoIcons.info_circle,
                onTap: () => context.pushNamed(Routes.aboutHere(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Settings > About: version, schema version, last error code and a copy
/// button. Contains error codes and types only, never task or subject content.
class AboutDiagnosticsScreen extends ConsumerWidget {
  const AboutDiagnosticsScreen({super.key});

  static String diagnosticsText(ErrorLog log) {
    final buffer = StringBuffer()
      ..writeln('SemesterOS ${AppInfo.version}')
      ..writeln('Data format (schema) ${AppInfo.schemaVersion}')
      ..writeln('Recent errors: ${log.entries.length}');
    for (final entry in log.entries.reversed.take(20)) {
      buffer.writeln(entry.format());
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(errorLogProvider);
    final last = log.last;
    return DetailScaffold(
      title: 'About & diagnostics',
      body: _SettingsColumn(
        children: [
          SettingsSection(
            header: 'This app',
            tiles: [
              const SettingsTile(title: 'Version', value: AppInfo.version),
              SettingsTile(
                title: 'Data format',
                value: '${AppInfo.schemaVersion}',
              ),
              const SettingsTile(
                title: 'Your data',
                subtitle: 'Everything stays on this device.',
              ),
            ],
          ),
          SettingsSection(
            header: 'Diagnostics',
            tiles: [
              SettingsTile(
                title: 'Last error',
                value: last == null ? 'None' : '${last.code} (${last.type})',
              ),
              SettingsTile(
                title: 'Copy diagnostics',
                isAction: true,
                onTap: () async {
                  await Clipboard.setData(
                    ClipboardData(text: diagnosticsText(log)),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Diagnostics copied')),
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A settings list: clear of side insets and no wider than a reading column
/// (RESPONSIVE_DESIGN §1).
class _SettingsColumn extends StatelessWidget {
  const _SettingsColumn({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
        child: ListView(children: children),
      ),
    ),
  );
}
