import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../errors/failure.dart';

/// Shown instead of a screen's content when it fails (DESIGN_SYSTEM §7):
/// what happened, a way forward, and the error code for support.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.error,
    this.onRetry,
    this.onGoToToday,
    this.goToToday = false,
  });

  final Object error;
  final VoidCallback? onRetry;
  final VoidCallback? onGoToToday;

  /// Offers "Go to Today" (ERRORS.md, SEM-APP-001) without the screen having
  /// to wire it: any screen but Today itself and onboarding.
  final bool goToToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failure = error is Failure
        ? error as Failure
        : const UnexpectedFailure();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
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
              Text(failure.userMessage, style: theme.textTheme.titleLarge),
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
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Retry'),
                    ),
                  if (onGoToToday != null || goToToday)
                    OutlinedButton(
                      onPressed:
                          onGoToToday ??
                          () => GoRouter.of(context).goNamed(Routes.today),
                      child: const Text('Go to Today'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
