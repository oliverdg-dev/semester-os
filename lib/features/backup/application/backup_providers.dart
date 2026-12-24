import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../data/backup_file_gateway.dart';
import '../data/backup_repository.dart';
import 'backup_service.dart';

final backupFileGatewayProvider = Provider<BackupFileGateway>(
  (ref) => const PlatformBackupFileGateway(),
);

/// A widget test overrides it: an isolate never answers in the fake-async zone.
final backupEncoderProvider = Provider<BackupEncoder>(
  (ref) => encodeBackupInIsolate,
);

final backupRepositoryProvider = Provider<BackupRepository>(
  (ref) => BackupRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
    encode: ref.watch(backupEncoderProvider),
  ),
);

/// When the last backup was saved (UTC milliseconds), or null when never.
final lastBackupProvider = StreamProvider<int?>(
  (ref) => ref.watch(backupRepositoryProvider).watchLastExport(),
  retry: databaseReadRetry,
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(backupRepositoryProvider),
    ref.watch(backupFileGatewayProvider),
    zone: ref.watch(zoneConverterProvider),
    log: ref.watch(errorLogProvider),
  ),
);
