import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Insights',
      body: EmptyState(
        headline: 'Insights appear after your first studied session',
        message: 'Start a session and come back here.',
        actionLabel: 'Go to Today',
        onAction: () => context.goNamed(Routes.today),
      ),
    );
  }
}
