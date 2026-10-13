import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../domain/undo_token.dart';
import 'failure_feedback.dart';

/// The one registry of in-memory undo tokens (ARCHITECTURE §8). Navigation
/// expires it (see `buildRouter`), so Undo is only possible right after the
/// delete, on the screen that made it.
final undoRegistryProvider = Provider<UndoRegistry>((ref) => UndoRegistry());

/// How long the Undo snackbar stays (UX_FLOWS §4).
const undoSnackBarDuration = Duration(seconds: 10);

/// FAB (56) plus its margins, kept clear of the snackbar on Android.
const double _fabClearance = 56 + Space.lg * 2;

/// Shows [message] with an Undo action for 10 seconds and keeps [token] valid
/// for exactly as long: the token expires when the snackbar closes, when
/// another delete replaces it, or on navigation, and the snackbar closes when
/// the token expires. A failed Undo shows its coded message.
void showUndoSnackBar(
  BuildContext context,
  WidgetRef ref, {
  required String message,
  required UndoToken token,
}) {
  ref.read(undoRegistryProvider).register(token);
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  // The root Scaffold shows the snackbar, so a page's own FAB (Android) would
  // sit underneath it. Leave the FAB's corner free.
  final cupertino = isCupertinoPlatform(Theme.of(context).platform);
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: undoSnackBarDuration,
      // A snackbar with an action stays until dismissed by default; Undo is
      // only valid for 10 seconds (ARCHITECTURE §8).
      persist: false,
      margin: cupertino
          ? null
          : const EdgeInsetsDirectional.fromSTEB(
              Space.lg,
              0,
              _fabClearance,
              Space.lg,
            ),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          try {
            await token.undo();
          } on Object catch (error, stack) {
            if (!context.mounted) return;
            reportFailure(context, ref, error, stack);
          }
        },
      ),
    ),
  );
  var closed = false;
  token.onExpire(() {
    if (!closed) controller.close();
  });
  controller.closed.then((_) {
    closed = true;
    token.expire();
  });
}
