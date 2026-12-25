import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';

/// The hand-written version 1 file, with every optional field left out.
Map<String, dynamic> fixtureJson() =>
    jsonDecode(File('test/fixtures/backup_v1.json').readAsStringSync())
        as Map<String, dynamic>;

/// The fixture after [change].
Map<String, dynamic> changed(void Function(Map<String, dynamic> json) change) {
  final json = fixtureJson();
  change(json);
  return json;
}

/// The row [index] of the table [key].
Map<String, dynamic> rowOf(
  Map<String, dynamic> json,
  String key, [
  int i = 0,
]) => (json[key] as List)[i] as Map<String, dynamic>;

Uint8List textBytes(String text) => utf8.encode(text);

Uint8List jsonBytes(Object? json) => textBytes(jsonEncode(json));

/// The failure [bytes] are refused with; fails the test when they are read.
Failure failureOf(Uint8List bytes) {
  try {
    decodeBackup(bytes);
  } on Failure catch (failure) {
    return failure;
  }
  fail('the backup was accepted');
}

/// Writes [d] into [db] the way an import does.
Future<void> importBackup(AppDatabase db, BackupDocument d) =>
    BackupRepository(db, clock: const Clock()).restore(d);
