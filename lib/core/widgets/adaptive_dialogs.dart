import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../time/civil_format.dart';
import 'keyboard_focus.dart';

/// Dialogs, sheets and pickers that follow the platform (BD6, DESIGN_SYSTEM
/// §9, §13): iOS gets alerts and action sheets, Android Material dialogs and
/// bottom sheets. Screens call these and never branch on the platform
/// themselves.

/// One row of [showActionList] or [showOptionPicker].
class AdaptiveAction<T> {
  const AdaptiveAction({
    required this.label,
    required this.value,
    this.isDestructive = false,
    this.isDefault = false,
    this.isSelected = false,
    this.icon,
    this.iosIcon,
  });

  final String label;
  final T value;
  final bool isDestructive;

  /// The suggested choice (bold on iOS).
  final bool isDefault;

  /// Marks the current value in a picker.
  final bool isSelected;
  final IconData? icon;
  final IconData? iosIcon;
}

bool _cupertino(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform);

/// The app's one iOS alert. Flutter's own actions take no keyboard focus, so
/// each gets it here, and Escape closes the alert with no result: what every
/// caller reads as Cancel, never as the other action.
class AdaptiveAlert extends StatelessWidget {
  const AdaptiveAlert({
    super.key,
    this.title,
    this.content,
    required this.actions,
  });

  final Widget? title;
  final Widget? content;
  final List<CupertinoDialogAction> actions;

  @override
  Widget build(BuildContext context) => Focus(
    // Holds the focus until Tab moves it to an action, so Escape arrives.
    autofocus: true,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      }
      // Enter uses the default action until Tab has chosen one; a focused
      // action or text field keeps the key.
      if (node.hasPrimaryFocus &&
          (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
        final chosen = actions.where((a) => a.isDefaultAction).firstOrNull;
        if (chosen != null) {
          chosen.onPressed!();
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    },
    child: CupertinoAlertDialog(
      title: title,
      content: content,
      actions: [
        for (final a in actions)
          // Above this text scale Flutter's own action is no button to a
          // screen reader (dialog.dart, `_isInAccessibilityMode`).
          if (MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4)
            Semantics(
              button: true,
              onTap: a.onPressed,
              child: KeyboardTarget(onActivate: a.onPressed!, child: a),
            )
          else
            KeyboardTarget(onActivate: a.onPressed!, child: a),
      ],
    ),
  );
}

/// Cancel / confirm. Resolves true only when the student confirms.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String? spokenMessage,
  required String confirmLabel,
  bool destructive = true,
  String cancelLabel = 'Cancel',
}) async {
  final result = _cupertino(context)
      ? await showCupertinoDialog<bool>(
          context: context,
          // A tap outside is Cancel, as on Android.
          barrierDismissible: true,
          builder: (context) => AdaptiveAlert(
            title: Text(title),
            content: message == null
                ? null
                : Text(
                    message,
                    semanticsLabel: spokenMessage ?? spokenText(message),
                  ),
            actions: [
              CupertinoDialogAction(
                // The safe choice reads as the default.
                isDefaultAction: destructive,
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(cancelLabel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: destructive,
                isDefaultAction: !destructive,
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        )
      : await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: message == null
                ? null
                : Text(
                    message,
                    semanticsLabel: spokenMessage ?? spokenText(message),
                  ),
            scrollable: true,
            actions: [
              TextButton(
                // So Enter alone never destroys anything.
                autofocus: destructive,
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(cancelLabel),
              ),
              TextButton(
                style: destructive
                    ? TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      )
                    : null,
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        );
  return result ?? false;
}

enum ReplaceChoice { backUpFirst, replace }

/// The confirmation before all data is replaced (UX_FLOWS §10), with a way to
/// back up first. Null is Cancel, which Enter, Escape, Back and a tap outside
/// also are; replacing is never the default. [note] says how a back-up ended.
Future<ReplaceChoice?> showReplaceDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? note,
  required String backUpLabel,
  required String replaceLabel,
  String cancelLabel = 'Cancel',
}) {
  final body = Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: _cupertino(context)
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      Text(message),
      if (note != null) ...[
        const SizedBox(height: Space.md),
        Semantics(liveRegion: true, child: Text(note)),
      ],
    ],
  );
  if (_cupertino(context)) {
    return showCupertinoDialog<ReplaceChoice>(
      context: context,
      barrierDismissible: true,
      builder: (context) => AdaptiveAlert(
        title: Text(title),
        content: body,
        actions: [
          CupertinoDialogAction(
            onPressed: () =>
                Navigator.of(context).pop(ReplaceChoice.backUpFirst),
            child: Text(backUpLabel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(ReplaceChoice.replace),
            child: Text(replaceLabel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(cancelLabel),
          ),
        ],
      ),
    );
  }
  return showDialog<ReplaceChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      // The buttons scroll with the text: as `actions` they stay put, and
      // three long ones do not fit a small window at large text.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          body,
          const SizedBox(height: Space.lg),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: Space.sm,
            children: [
              TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(ReplaceChoice.backUpFirst),
                child: Text(backUpLabel),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () =>
                    Navigator.of(context).pop(ReplaceChoice.replace),
                child: Text(replaceLabel),
              ),
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(cancelLabel),
              ),
            ],
          ),
        ],
      ),
      scrollable: true,
    ),
  );
}

/// A spinner over the whole app that cannot be dismissed, for a write nothing
/// may run beside. The caller pops it from the root navigator.
void showBlockingProgress(BuildContext context, String message) {
  final ios = _cupertino(context);
  final content = Semantics(
    liveRegion: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ios
            ? const CupertinoActivityIndicator()
            : const CircularProgressIndicator(),
        const SizedBox(height: Space.md),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: ios
          ? CupertinoAlertDialog(content: content)
          : AlertDialog(content: content, scrollable: true),
    ),
  );
}

/// A message with a single OK, for a refusal the student must read (for
/// example "Finish or skip the current session first.").
Future<void> showNoticeDialog(
  BuildContext context, {
  required String message,
  String? title,
  String okLabel = 'OK',
}) async {
  if (_cupertino(context)) {
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => AdaptiveAlert(
        title: title == null ? null : Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(okLabel),
          ),
        ],
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: title == null ? null : Text(title),
      content: Text(message),
      scrollable: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(okLabel),
        ),
      ],
    ),
  );
}

/// A list of actions: an action sheet on iOS, a bottom sheet on Android.
/// Resolves to the chosen value, or null when dismissed.
Future<T?> showActionList<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<AdaptiveAction<T>> actions,
  String cancelLabel = 'Cancel',
}) {
  if (_cupertino(context)) {
    return showCupertinoModalPopup<T>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        // The sheet's own grey for a title is under 4.5:1 on its surface.
        title: title == null
            ? null
            : Text(
                title,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
        message: message == null ? null : Text(message),
        actions: [
          for (final a in actions)
            CupertinoActionSheetAction(
              isDestructiveAction: a.isDestructive,
              isDefaultAction: a.isDefault,
              onPressed: () => Navigator.of(context).pop(a.value),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(child: Text(a.label, textAlign: TextAlign.center)),
                  if (a.isSelected) ...[
                    const SizedBox(width: Space.sm),
                    const Icon(CupertinoIcons.check_mark, size: 18),
                  ],
                ],
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(cancelLabel),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    // Above the whole shell, so a snackbar still showing never covers it.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  0,
                  Space.lg,
                  Space.sm,
                ),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  0,
                  Space.lg,
                  Space.sm,
                ),
                child: Text(message),
              ),
            for (final a in actions)
              ListTile(
                leading: a.icon == null
                    ? null
                    : Icon(
                        a.icon,
                        color: a.isDestructive
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                title: Text(
                  a.label,
                  style: a.isDestructive
                      ? TextStyle(color: Theme.of(context).colorScheme.error)
                      : null,
                ),
                trailing: a.isSelected ? const Icon(Icons.check) : null,
                selected: a.isSelected,
                onTap: () => Navigator.of(context).pop(a.value),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Picks one value from a short list (a task type): the same sheet as
/// [showActionList], with the current value marked.
Future<T?> showOptionPicker<T>(
  BuildContext context, {
  required String title,
  required List<AdaptiveAction<T>> options,
}) => showActionList<T>(context, title: title, actions: options);

/// Text shown next to a destructive action in an inline row, in the danger
/// color (DESIGN_SYSTEM §2: danger is for destructive confirmations).
Color destructiveColor(BuildContext context) =>
    Theme.of(context).colorScheme.error;

/// A bar button that reads like the platform's: a text button in the iOS
/// navigation bar or an Android app bar action. Used for "Save".
class BarTextButton extends StatelessWidget {
  const BarTextButton({super.key, required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (_cupertino(context)) {
      return CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        minimumSize: const Size(44, 44),
        onPressed: onPressed,
        child: Text(
          label,
          style: const TextStyle(fontFamily: kIosSystemFontFamily),
        ),
      );
    }
    return TextButton(onPressed: onPressed, child: Text(label));
  }
}
