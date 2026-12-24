import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../errors/failure.dart';
import 'app_button.dart';
import 'page_scaffold.dart';

/// Shown instead of a screen's content when it fails (DESIGN_SYSTEM §7):
/// what happened, a way forward, and the error code for support.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.error,
    this.onRetry,
    this.onGoToToday,
    this.goToToday = false,
    this.gutter = true,
  });

  final Object error;
  final VoidCallback? onRetry;
  final VoidCallback? onGoToToday;

  /// Offers "Go to Today" (ERRORS.md, SEM-APP-001) without the screen having
  /// to wire it: any screen but Today itself and onboarding.
  final bool goToToday;

  /// False where the page already pads its content, as [PageScaffold] does.
  final bool gutter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failure = error is Failure
        ? error as Failure
        : const UnexpectedFailure();
    final side = gutter ? pageGutter(context) : 0.0;
    // Top-start on the gutter, where the content would be, as EmptyState. It
    // scrolls when the window is shorter than the words.
    return SafeArea(
      top: false,
      bottom: false,
      left: gutter,
      right: gutter,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.fromLTRB(side, Space.lg, side, Space.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                const SizedBox(height: Space.sm),
                Text(
                  'Error code ${failure.code}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: Space.xl),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    if (onRetry != null)
                      AppButton.filled(label: 'Retry', onPressed: onRetry),
                    if (onGoToToday != null || goToToday)
                      AppButton.secondary(
                        label: 'Go to Today',
                        onPressed:
                            onGoToToday ??
                            () =>
                                goToTabRoot(GoRouter.of(context), Routes.today),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
