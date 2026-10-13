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

/// Margin that leaves the FAB's corner free of a snackbar (Android; iOS has no
/// FAB, so null). The root Scaffold shows snackbars, so a page's own FAB would
/// otherwise sit underneath one and could not be tapped while it shows.
EdgeInsetsGeometry? fabClearMargin(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform)
    ? null
    : const EdgeInsetsDirectional.fromSTEB(
        Space.lg,
        0,
        _fabClearance,
        Space.lg,
      );

/// Shows [message] as a plain confirmation snackbar that keeps the FAB free.
void showConfirmationSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), margin: fabClearMargin(context)),
    );
}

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
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: undoSnackBarDuration,
      // A snackbar with an action stays until dismissed by default; Undo is
      // only valid for 10 seconds (ARCHITECTURE §8).
      persist: false,
      margin: fabClearMargin(context),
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
