import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/error_log.dart';
import '../errors/failure.dart';
import 'adaptive_dialogs.dart';
import 'undo_snackbar.dart';

/// Tells the student a user action failed, in the failure's plain words with
/// its code (docs/ERRORS.md), and records it in the error log.
///
/// A refusal the student can fix right now (a live session blocks the delete)
/// is a dialog they must read; everything else is a snackbar. Errors that are
/// not [Failure]s are logged and shown as the generic "Something went wrong".
void reportFailure(
  BuildContext context,
  WidgetRef ref,
  Object error, [
  StackTrace? stack,
]) {
  final failure = recordFailure(ref.read(errorLogProvider), error, stack);
  if (failure is TaskHasLiveSessionFailure) {
    showNoticeDialog(context, message: failure.userMessage);
    return;
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(messageSnackBar('${failure.userMessage} (${failure.code})'));
}

/// The words for a failed save, with its code, for a message shown inside a
/// sheet (a snackbar would sit behind it). Records the failure like
/// [reportFailure] does.
String failureMessage(WidgetRef ref, Object error, [StackTrace? stack]) {
  final failure = recordFailure(ref.read(errorLogProvider), error, stack);
  return '${failure.userMessage} (${failure.code})';
}

/// [error] as a coded [Failure], kept in [log] when it is worth keeping.
Failure recordFailure(ErrorLog log, Object error, [StackTrace? stack]) {
  final failure = error is Failure ? error : const UnexpectedFailure();
  // Refusals the student can act on are not errors worth keeping.
  if (failure is! TaskHasLiveSessionFailure &&
      failure is! InvalidInputFailure &&
      failure is! NotFoundFailure) {
    log.record(error, stack);
  }
  return failure;
}
