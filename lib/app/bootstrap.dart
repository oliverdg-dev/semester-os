import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/database/app_database.dart';
import '../core/database/db_files.dart';
import '../core/database/db_guard.dart';
import '../core/errors/error_log.dart';
import '../core/errors/error_log_observer.dart';
import '../core/errors/failure.dart';
import 'app.dart';
import 'recovery_app.dart';

/// Default retry policy for every provider: no automatic retries, so failures
/// surface as ErrorState immediately (ARCHITECTURE §4). Database read providers
/// opt in to one retry with [databaseReadRetry].
Duration? noRetry(int retryCount, Object error) => null;

/// One retry after 200 ms for providers that read the database.
Duration? databaseReadRetry(int retryCount, Object error) =>
    retryCount < 1 ? const Duration(milliseconds: 200) : null;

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
/// before Drift can migrate it. [openFile] is the seam for tests.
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

  final version = guard.foundVersion;
  if (version != null &&
      version > 0 &&
      version < files.supportedSchemaVersion) {
    try {
      files.createBackup();
    } on Object catch (error, stack) {
      log.record(error, stack);
    }
  }

  final db = openFile(File(files.dbPath));
  try {
    await db.customSelect('SELECT 1').get();
  } on Object catch (error, stack) {
    log.record(error, stack);
    await db.close();
    return refused(const DatabaseCorruptFailure());
  }
  return DatabaseOpenResult.opened(db);
}

/// Opens the database safely and returns the root widget: the app, or the
/// recovery screen when the file must not be opened.
Future<Widget> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = ErrorLog();
  installGlobalErrorHandlers(log);

  final dir = await getApplicationSupportDirectory();
  final files = DbFiles(dir);
  final initial = await openDatabaseSafely(files, log);
  return AppHost(files: files, log: log, initial: initial);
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
  });

  final DbFiles files;
  final ErrorLog log;
  final DatabaseOpenResult initial;

  /// Seam for tests; defaults to [openDatabaseSafely].
  final Future<DatabaseOpenResult> Function(DbFiles files, ErrorLog log)
  openDatabase;
  final WidgetBuilder appBuilder;

  static Widget _defaultApp(BuildContext context) => const SemesterOsApp();

  @override
  State<AppHost> createState() => _AppHostState();
}

class _AppHostState extends State<AppHost> {
  late DatabaseOpenResult _state = widget.initial;
  int _generation = 0;
  Future<void> _closing = Future.value();

  @override
  void initState() {
    super.initState();
    widget.log.runtimeFailure.addListener(_onRuntimeFailure);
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
      _generation++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final db = _state.db;
    if (db == null) {
      return RecoveryApp(
        key: ValueKey('recovery-$_generation'),
        failure: _state.failure!,
        canRestore: _state.canRestore,
        onRestore: () => _recover(widget.files.restoreFromBackup),
        onStartFresh: () => _recover(widget.files.moveAside),
      );
    }
    return ProviderScope(
      key: ValueKey('app-$_generation'),
      retry: noRetry,
      observers: [ErrorLogObserver(widget.log)],
      overrides: [
        errorLogProvider.overrideWithValue(widget.log),
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: Builder(builder: widget.appBuilder),
    );
  }
}
