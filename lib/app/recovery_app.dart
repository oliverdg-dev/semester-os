import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/errors/failure.dart';
import '../core/time/civil_format.dart';
import '../core/time/civil_time.dart';
import '../core/widgets/page_scaffold.dart';
import '../core/widgets/settings_list.dart';
import 'theme/app_theme.dart';
import 'theme/tokens.dart';

/// Shown instead of the app when the database file must not be opened
/// (UX_FLOWS §11, ARCHITECTURE §10). The host supplies what the buttons do, so
/// this screen only decides what to show and reports a failed action.
class RecoveryApp extends StatelessWidget {
  const RecoveryApp({
    super.key,
    required this.failure,
    this.canRestore = false,
    this.backupTime,
    this.onRestore,
    this.onStartFresh,
    this.onRetry,
  });

  final Failure failure;

  /// Whether a usable backup exists. "Restore from a backup" is absent
  /// otherwise, so every visible control works.
  final bool canRestore;

  /// When that backup was written; null when unknown.
  final DateTime? backupTime;
  final Future<void> Function()? onRestore;
  final Future<void> Function()? onStartFresh;

  /// Opens the same file again; offered only when its upgrade failed.
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SemesterOS',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: RecoveryScreen(
        failure: failure,
        canRestore: canRestore && onRestore != null,
        backupTime: backupTime,
        onRestore: onRestore,
        onStartFresh: onStartFresh,
        onRetry: onRetry,
      ),
    );
  }
}

class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({
    super.key,
    required this.failure,
    required this.canRestore,
    this.backupTime,
    this.onRestore,
    this.onStartFresh,
    this.onRetry,
  });

  final Failure failure;
  final bool canRestore;
  final DateTime? backupTime;
  final Future<void> Function()? onRestore;
  final Future<void> Function()? onStartFresh;
  final Future<void> Function()? onRetry;

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen> {
  bool _showDetails = false;
  bool _busy = false;
  Failure? _actionFailure;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _actionFailure = null;
    });
    try {
      await action();
    } on Object {
      // The host replaces this screen on success. A failure keeps it, with a
      // coded message; the error text itself is never shown (no file content).
      if (mounted) {
        setState(() => _actionFailure = const DatabaseRecoveryFailure());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gutter = pageGutter(context);
    final failure = widget.failure;
    final onStartFresh = widget.onStartFresh;
    final onRestore = widget.onRestore;
    final hint = switch (failure) {
      DatabaseTooNewFailure() =>
        'Update SemesterOS to open it, or restore an older backup.',
      DatabaseUpgradeFailure(diskFull: true) =>
        'Your device is out of storage. Free up some space, then try again.',
      DatabaseUpgradeFailure() => 'You can try again now.',
      _ => null,
    };
    final onRetry = failure is DatabaseUpgradeFailure ? widget.onRetry : null;

    return DetailScaffold(
      title: 'SemesterOS',
      body: SafeArea(
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
            child: ListView(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    Space.xl,
                    gutter,
                    Space.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 32,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: Space.lg),
                      Semantics(
                        header: true,
                        child: Text(
                          failure.userMessage,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      if (hint != null) ...[
                        const SizedBox(height: Space.sm),
                        Text(hint, style: theme.textTheme.bodyMedium),
                      ],
                    ],
                  ),
                ),
                SettingsSection(
                  tiles: [
                    if (onRetry != null)
                      SettingsTile(
                        title: 'Try again',
                        icon: Icons.refresh,
                        iosIcon: CupertinoIcons.refresh,
                        isAction: true,
                        onTap: _busy ? null : () => _run(onRetry),
                      ),
                    if (widget.canRestore)
                      SettingsTile(
                        title: 'Restore from a backup',
                        subtitle: switch (widget.backupTime?.toLocal()) {
                          null => 'Use the backup saved on this device.',
                          final at =>
                            'Use the backup saved on this device on '
                                '${_day(at)}.',
                        },
                        icon: Icons.restore,
                        iosIcon: CupertinoIcons.arrow_counterclockwise,
                        isAction: true,
                        onTap: _busy || onRestore == null
                            ? null
                            : () => _run(onRestore),
                      ),
                    if (onStartFresh != null)
                      SettingsTile(
                        title: 'Start fresh',
                        subtitle:
                            'Your current data stays saved as a file; '
                            'nothing is deleted.',
                        icon: Icons.add_circle_outline,
                        iosIcon: CupertinoIcons.add_circled,
                        isAction: true,
                        onTap: _busy ? null : () => _run(onStartFresh),
                      ),
                    SettingsTile(
                      title: _showDetails ? 'Hide details' : 'Show details',
                      icon: Icons.info_outline,
                      iosIcon: CupertinoIcons.info_circle,
                      isAction: true,
                      onTap: () => setState(() => _showDetails = !_showDetails),
                    ),
                  ],
                ),
                if (_actionFailure case final f?)
                  _Note(
                    gutter: gutter,
                    text: '${f.userMessage} Error code ${f.code}',
                    color: theme.colorScheme.error,
                  ),
                if (_showDetails)
                  _Note(
                    gutter: gutter,
                    text: 'Error code ${failure.code}',
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Fri 16 Oct", with the year when it is not this one: a backup can be old.
String _day(DateTime at) {
  final day = formatCivilDate(CivilDate(at.year, at.month, at.day));
  return at.year == clock.now().year ? day : '$day ${at.year}';
}

class _Note extends StatelessWidget {
  const _Note({required this.gutter, required this.text, required this.color});

  final double gutter;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, 0),
    child: Semantics(
      liveRegion: true,
      child: SelectableText(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color),
      ),
    ),
  );
}
