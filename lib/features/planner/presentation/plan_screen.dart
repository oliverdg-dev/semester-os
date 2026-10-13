import 'package:flutter/widgets.dart';

import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../tasks/presentation/quick_add_sheet.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Plan',
      // iOS "+" in the navigation bar; Android has the shell's button.
      addAction: PageAddAction(
        label: 'Quick add',
        showFabOnAndroid: false,
        onPressed: () => showQuickAdd(context),
      ),
      body: const EmptyState(
        headline: 'No plan yet',
        message: 'Add a deadline and your study times, then generate a plan.',
      ),
    );
  }
}
