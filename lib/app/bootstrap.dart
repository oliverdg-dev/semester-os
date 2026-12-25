import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path_provider/path_provider.dart';

import '../core/database/app_database.dart';
import '../core/database/db_files.dart';
import '../core/database/db_guard.dart';
import '../core/dev/dev_tools.dart';
import '../core/dev/seed_semester.dart';
import '../core/errors/error_log.dart';
import '../core/errors/error_log_observer.dart';
import '../core/errors/failure.dart';
import '../core/errors/retry_policy.dart';
import '../core/time/clock_provider.dart';
import '../features/backup/application/backup_providers.dart';
import '../features/backup/data/backup_file_gateway.dart';
import '../features/reminders/application/reminder_providers.dart';
import '../features/reminders/data/plugin_reminder_scheduler.dart';
import 'app.dart';
import 'recovery_app.dart';

export '../core/errors/retry_policy.dart';
export '../features/reminders/application/reminder_providers.dart'
    show reminderSchedulerProvider;

/// Routes uncaught framework and platform errors into [log] instead of a blank
/// screen. Error widgets come from each screen's ErrorState.
void installGlobalErrorHandlers(ErrorLog log) {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    log.record(details.exception, details.stack);
    if (kDebugMode) previous?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log.record(error, stack);
    return true;
  };
}

/// What opening the database produced: a database, or the failure that sends
/// the user to the recovery screen. [canRestore] says a usable backup exists.
class DatabaseOpenResult {
  const DatabaseOpenResult.opened(AppDatabase this.db)
    : failure = null,
      canRestore = false;
  const DatabaseOpenResult.failed(
    Failure this.failure, {
    this.canRestore = false,
  }) : db = null;

  final AppDatabase? db;
  final Failure? failure;
  final bool canRestore;
}

/// Guards, then opens, the database in [files] (ARCHITECTURE §10). Never
/// throws: every failure becomes a [DatabaseOpenResult.failed].
///
/// A file written by an older schema version is backed up with `VACUUM INTO`
/// before Drift can migrate it, and is not migrated when the backup cannot be
/// written. A failed upgrade is [DatabaseUpgradeFailure]: the file is as it
/// was, so there is nothing to restore. [openFile] is the seam for tests.
Future<DatabaseOpenResult> openDatabaseSafely(
  DbFiles files,
  ErrorLog log, {
  AppDatabase Function(File file) openFile = AppDatabase.file,
}) async {
  DatabaseOpenResult refused(Failure failure) {
    log.record(failure);
    return DatabaseOpenResult.failed(
      failure,
      canRestore: files.hasRestorableBackup,
    );
  }

  final guard = files.check();
  if (!guard.canOpen) {
    return refused(
      guard.status == DbGuardStatus.tooNew
          ? DatabaseTooNewFailure(
              found: guard.foundVersion ?? 0,
              supported: files.supportedSchemaVersion,
            )
          : const DatabaseCorruptFailure(),
    );
  }

  DatabaseOpenResult notUpgraded(Object cause) {
    final failure = DatabaseUpgradeFailure(diskFull: DbGuard.isDiskFull(cause));
    log.record(failure);
    return DatabaseOpenResult.failed(failure);
  }

  final version = guard.foundVersion;
  final upgrading =
      version != null && version > 0 && version < files.supportedSchemaVersion;
  if (upgrading) {
    try {
      files.createBackup();
    } on Object catch (error, stack) {
      log.record(error, stack);
      return notUpgraded(error);
    }
  }

  final db = openFile(File(files.dbPath));
  try {
    await db.customSelect('SELECT 1').get();
  } on Object catch (error, stack) {
    log.record(error, stack);
    await db.close();
    // A partly-built file and real corruption are not upgrade problems.
    return upgrading && !db.partlyBuilt && !DbGuard.isCorruption(error)
        ? notUpgraded(error)
        : refused(const DatabaseCorruptFailure());
  }
  return DatabaseOpenResult.opened(db);
}

/// Opens the database safely and returns the root widget: the app, or the
/// recovery screen when the file must not be opened.
Future<Widget> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = ErrorLog();
  installGlobalErrorHandlers(log);
  // Copies of data left by a save or open dialog of an earlier run. Not awaited:
  // it never throws, and the start does not wait for it.
  unawaited(const PlatformBackupFileGateway().deleteLeftovers());

  final dir = await getApplicationSupportDirectory();
  final files = DbFiles(dir);
  final initial = await openDatabaseSafely(files, log);
  return AppHost(
    files: files,
    log: log,
    initial: initial,
    // The only place the notification plugin is created.
    reminders: Platform.isAndroid || Platform.isIOS
        ? PluginReminderScheduler()
        : null,
  );
}

/// Root of the running app. Shows the app while the database is healthy and the
/// recovery screen when it is not, either at start or when corruption surfaces
/// at runtime ([ErrorLog.runtimeFailure]). Recovery actions end by opening the
/// database again, so the app starts over on the new file.
class AppHost extends StatefulWidget {
  const AppHost({
    super.key,
    required this.files,
    required this.log,
    required this.initial,
    this.openDatabase = openDatabaseSafely,
    this.appBuilder = _defaultApp,
    this.overrides = const [],
    this.reminders,
  });

  final DbFiles files;
  final ErrorLog log;
  final DatabaseOpenResult initial;

  /// Seam for tests; defaults to [openDatabaseSafely].
  final Future<DatabaseOpenResult> Function(DbFiles files, ErrorLog log)
  openDatabase;
  final WidgetBuilder appBuilder;

  /// Seam for tests: more overrides for the app's providers.
  final List<Override> overrides;

  /// Lives as long as the process: it remembers that the launch tap was taken
  /// and runs one scheduling call at a time.
  final ReminderScheduler? reminders;

  static Widget _defaultApp(BuildContext context) => const SemesterOsApp();

  @override
  State<AppHost> createState() => _AppHostState();
}

class _AppHostState extends State<AppHost> {
  late DatabaseOpenResult _state = widget.initial;
  int _generation = 0;
  Future<void> _closing = Future.value();
  bool _restored = false;

  /// An import replaced everything: the app starts over on the same database,
  /// as it would at launch (onboarding decided again, missed sessions looked
  /// for once).
  // The new app's reminder service plans again, so an import is covered; a
  // restored `notificationsEnabled` is checked against this device's
  // permission there.
  void _dataReplaced() {
    if (!mounted) return;
    setState(() {
      _restored = true;
      _devNotice = null;
      _generation++;
    });
  }

  // Settings > Developer. A release build never calls what follows, so these
  // stay as they are.
  DevClock _devClock = DevClock.off;
  Duration _devOffset = Duration.zero;
  String? _devNotice;

  /// The app is taken down while its data is swapped.
  bool _devHeld = false;

  /// In memory only: a new process starts on the real time.
  void _devSetClock(DevClock choice, Duration offset) {
    if (!mounted) return;
    setState(() {
      _devClock = choice;
      _devOffset = offset;
      _devNotice = null;
      _restored = false;
      _generation++;
    });
  }

  Future<void> _devStartOver({required bool reset, required bool seed}) async {
    final db = _state.db;
    if (db == null || _devHeld || !mounted) return;
    _devNotice = null;
    setState(() => _devHeld = true);
    try {
      // The old app is gone after this frame: nothing of it reads the database
      // while it closes. Not provable by a test, so do not drop it for that.
      await WidgetsBinding.instance.endOfFrame;
      if (reset) {
        _cancelReminders();
        // A write the old app had started finishes first: an empty
        // transaction waits its turn behind it.
        await db
            .transaction(() => db.customSelect('SELECT 1').get())
            .then((_) {}, onError: (Object _) {});
        _closing = db.close().catchError((Object _) {});
        try {
          await _recover(widget.files.moveAside);
        } on Object {
          // Nothing moved (and the error is logged): back to the same file.
          await _recover(() {});
          const failure = DatabaseRecoveryFailure();
          _devNotice = '${failure.userMessage} (${failure.code})';
          return;
        }
      }
      final fresh = _state.db;
      if (kDebugMode && seed && fresh != null) {
        try {
          await SeedSemester.load(fresh);
          _devNotice = 'Sample semester loaded';
        } on Object catch (error, stack) {
          final code = widget.log.record(error, stack).code;
          _devNotice = "Couldn't load the sample semester ($code)";
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _devHeld = false;
          _restored = false;
          _generation++;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    widget.log.runtimeFailure.addListener(_onRuntimeFailure);
    if (_state.db == null) _cancelReminders();
  }

  /// Nothing stays scheduled from data that cannot be opened; the app plans
  /// again when it opens.
  void _cancelReminders() {
    unawaited(
      widget.reminders?.cancelAll().catchError((
        Object error,
        StackTrace stack,
      ) {
        widget.log.record(error, stack);
      }),
    );
  }

  @override
  void dispose() {
    widget.log.runtimeFailure.removeListener(_onRuntimeFailure);
    super.dispose();
  }

  /// Corruption surfaced while the app was running. The error can be recorded
  /// during a build, so the switch happens after the current call finishes.
  void _onRuntimeFailure() {
    final failure = widget.log.runtimeFailure.value;
    final db = _state.db;
    if (failure == null || db == null) return;
    scheduleMicrotask(() {
      if (!mounted || _state.db != db) return;
      _closing = db.close().catchError((Object _) {});
      setState(() {
        _state = DatabaseOpenResult.failed(
          failure,
          canRestore: widget.files.hasRestorableBackup,
        );
      });
      // After the frame: the old app's reminder service is disposed by then.
      WidgetsBinding.instance.addPostFrameCallback((_) => _cancelReminders());
    });
  }

  Future<void> _recover(void Function() action) async {
    await _closing;
    try {
      action();
    } on Object catch (error, stack) {
      widget.log.record(error, stack);
      rethrow;
    }
    final result = await widget.openDatabase(widget.files, widget.log);
    widget.log.runtimeFailure.value = null;
    if (!mounted) return;
    setState(() {
      _state = result;
      _restored = false;
      // Said by the app it was for; `_devStartOver` sets its own afterwards.
      _devNotice = null;
      _generation++;
    });
  }

  static Clock _offsetClock(Duration offset) =>
      Clock(() => clock.now().add(offset));

  @override
  Widget build(BuildContext context) {
    if (kDebugMode && _devHeld) return const SizedBox.shrink();
    final db = _state.db;
    if (db == null) {
      return RecoveryApp(
        key: ValueKey('recovery-$_generation'),
        failure: _state.failure!,
        canRestore: _state.canRestore,
        backupTime: _state.canRestore ? widget.files.backupTime : null,
        onRestore: () => _recover(widget.files.restoreFromBackup),
        onStartFresh: () => _recover(widget.files.moveAside),
        onRetry: () => _recover(() {}),
      );
    }
    return ProviderScope(
      key: ValueKey('app-$_generation'),
      retry: noRetry,
      observers: [ErrorLogObserver(widget.log)],
      overrides: [
        errorLogProvider.overrideWithValue(widget.log),
        appDatabaseProvider.overrideWithValue(db),
        dataReplacedProvider.overrideWithValue(_dataReplaced),
        restoredProvider.overrideWithValue(_restored),
        if (widget.reminders case final reminders?)
          reminderSchedulerProvider.overrideWithValue(reminders),
        if (kDebugMode)
          devHostProvider.overrideWithValue(
            DevHost(
              clock: _devClock,
              notice: _devNotice,
              setClock: _devSetClock,
              startOver: _devStartOver,
            ),
          ),
        if (kDebugMode && _devClock != DevClock.off)
          clockProvider.overrideWithValue(_offsetClock(_devOffset)),
        ...widget.overrides,
      ],
      child: Builder(builder: widget.appBuilder),
    );
  }
}
