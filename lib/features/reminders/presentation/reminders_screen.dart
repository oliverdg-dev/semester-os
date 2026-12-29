import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/config/app_limits.dart';
import '../../../core/errors/failure.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/attention_banner.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../../settings/application/settings_providers.dart';
import '../application/reminder_providers.dart';

/// Copy of Settings > Reminders (UX_FLOWS §12).
abstract final class ReminderCopy {
  static const title = 'Reminders';
  static const toggle = 'Session reminders';
  static const taskNames = 'Show task names in notifications';
  static final when =
      'You get a reminder ${AppLimits.reminderLead.inMinutes} minutes before '
      'each study session.';
  static const androidLate =
      'On Android, reminders can arrive up to an hour late.';
  static const iosLate = 'Reminders may arrive a little late.';
  static const prePrompt =
      'SemesterOS can remind you 10 minutes before each study session. '
      'Allow notifications?';
  static const allow = 'Allow';
  static const notNow = 'Not now';
  static const offTitle = 'Notifications are off';
  static const offMessage = 'You can turn them on in system settings.';
  static const openSettings = 'Open system settings';
  static const allowAgain = 'Allow notifications';
}

/// Settings > Reminders: the switch, what notifications show, and the truth
/// about the system's permission.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  bool _busy = false;

  /// One change at a time: a second tap must not stack a second question.
  Future<void> _once(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      _busy = false;
    }
  }

  /// The app's own question, and only after "Allow" the system's. Answers
  /// whether notifications are now allowed; null when the student said "Not
  /// now" or left.
  Future<bool?> _ask() async {
    final scheduler = ref.read(reminderSchedulerProvider);
    if (await scheduler.isAllowed()) return true;
    if (!mounted) return null;
    final yes = await showConfirmDialog(
      context,
      title: ReminderCopy.title,
      message: ReminderCopy.prePrompt,
      confirmLabel: ReminderCopy.allow,
      cancelLabel: ReminderCopy.notNow,
      destructive: false,
    );
    if (!yes || !mounted) return null;
    final allowed = await scheduler.requestPermission();
    if (!mounted) return null;
    ref.invalidate(notificationsAllowedProvider);
    return allowed;
  }

  /// Turned on even when the system then says no: the screen says so, and a
  /// permission granted later takes effect without another tap.
  Future<void> _setEnabled(bool on) => _once(() async {
    final settings = ref.read(settingsRepositoryProvider);
    if (on && await _ask() == null) return;
    await settings.saveReminderPrefs(enabled: on);
  });

  /// The banner's "Allow notifications". A system that no longer shows its
  /// prompt answers no at once, so its settings open instead.
  Future<void> _allow() => _once(() async {
    final service = ref.read(reminderServiceProvider);
    final scheduler = ref.read(reminderSchedulerProvider);
    switch (await _ask()) {
      case true:
        await service.replan();
      case false:
        await scheduler.openSettings();
      case null:
    }
  });

  Future<void> _setNames(bool on) => _once(
    () => ref
        .read(settingsRepositoryProvider)
        .saveReminderPrefs(showTaskNames: on),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final gutter = pageGutter(context);
    final prefs = ref.watch(reminderPrefsProvider);
    final allowed = ref.watch(notificationsAllowedProvider).value;
    final service = ref.watch(reminderServiceProvider);
    final value = prefs.value;
    final switches = value == null
        ? const <Widget>[]
        : [
            SwitchRow(
              label: ReminderCopy.toggle,
              value: value.enabled,
              onChanged: _setEnabled,
            ),
            SwitchRow(
              label: ReminderCopy.taskNames,
              value: value.showTaskNames,
              onChanged: _setNames,
            ),
          ];
    return DetailScaffold(
      title: ReminderCopy.title,
      body: SettingsColumn(
        children: [
          if (value == null) ...[
            // Nothing until it is read: a switch shown early could be a lie.
            if (prefs.hasError)
              ErrorState(
                error: prefs.error!,
                onRetry: () => ref.invalidate(reminderPrefsProvider),
              ),
          ] else ...[
            if (ios)
              GroupedSection(
                footer: '${ReminderCopy.when} ${ReminderCopy.iosLate}',
                children: switches,
              )
            else
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...switches,
                    Text(
                      '${ReminderCopy.when} ${ReminderCopy.androidLate}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            if (value.enabled && allowed == false)
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, 0),
                child: AttentionBanner(
                  title: ReminderCopy.offTitle,
                  message: ReminderCopy.offMessage,
                  icon: Icons.notifications_off_outlined,
                  iosIcon: CupertinoIcons.bell_slash,
                  actionLabel: ReminderCopy.openSettings,
                  onAction: () =>
                      _once(ref.read(reminderSchedulerProvider).openSettings),
                  // Where the system was never asked (a restored backup), its
                  // settings may not list the app yet.
                  dismissLabel: ReminderCopy.allowAgain,
                  onDismiss: _allow,
                ),
              ),
            ValueListenableBuilder(
              valueListenable: service.failed,
              builder: (context, failed, _) {
                // Also when off: a reminder may then still be pending.
                if (!failed) return const SizedBox.shrink();
                const failure = ReminderScheduleFailure();
                return Padding(
                  padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, 0),
                  child: Text(
                    '${failure.userMessage} (${failure.code})',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: Space.lg),
        ],
      ),
    );
  }
}
