import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/widgets/form_widgets.dart';
import '../../domain/milestone.dart';
import '../task_form_copy.dart';

/// One milestone row of the form: its text, checked state and, for a saved
/// milestone, its id. Owns its text controller.
class MilestoneDraft {
  MilestoneDraft({this.id, String title = '', this.done = false})
    : controller = TextEditingController(text: title),
      key = UniqueKey();

  factory MilestoneDraft.from(Milestone m) =>
      MilestoneDraft(id: m.id, title: m.title, done: m.isCompleted);

  final String? id;
  final TextEditingController controller;
  final Key key;
  bool done;

  MilestoneInput toInput() =>
      MilestoneInput(id: id, title: controller.text, isCompleted: done);

  void dispose() => controller.dispose();
}

/// The checklist of the task form (UX_FLOWS §4): add, rename, check, move up
/// or down and remove. Reordering uses explicit Move up / Move down buttons
/// rather than a drag, so it works with a screen reader, a keyboard and large
/// text.
class MilestoneEditor extends StatelessWidget {
  const MilestoneEditor({
    super.key,
    required this.drafts,
    required this.errors,
    required this.onAdd,
    required this.onChanged,
    required this.onMove,
    required this.onRemove,
  });

  final List<MilestoneDraft> drafts;

  /// Inline error per row index.
  final Map<int, String> errors;
  final VoidCallback onAdd;

  /// A row's text or checkmark changed (index).
  final ValueChanged<int> onChanged;
  final void Function(int index, int delta) onMove;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cupertino = isCupertinoPlatform(theme.platform);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            TaskFormCopy.milestonesLabel,
            style: theme.textTheme.titleMedium,
          ),
        ),
        for (var i = 0; i < drafts.length; i++) ...[
          const SizedBox(height: Space.md),
          KeyedSubtree(
            key: drafts[i].key,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdaptiveTextField(
                  label: TaskFormCopy.milestoneLabel(i),
                  controller: drafts[i].controller,
                  errorText: errors[i],
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => onChanged(i),
                  leading: Semantics(
                    label: 'Milestone ${i + 1} done',
                    checked: drafts[i].done,
                    child: cupertino
                        ? CupertinoCheckbox(
                            value: drafts[i].done,
                            onChanged: (v) {
                              drafts[i].done = v ?? false;
                              onChanged(i);
                            },
                          )
                        : Checkbox(
                            value: drafts[i].done,
                            onChanged: (v) {
                              drafts[i].done = v ?? false;
                              onChanged(i);
                            },
                          ),
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    children: [
                      IconButton(
                        tooltip: 'Move milestone ${i + 1} up',
                        onPressed: i == 0 ? null : () => onMove(i, -1),
                        icon: Icon(
                          cupertino
                              ? CupertinoIcons.arrow_up
                              : Icons.arrow_upward,
                          color: muted,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Move milestone ${i + 1} down',
                        onPressed: i == drafts.length - 1
                            ? null
                            : () => onMove(i, 1),
                        icon: Icon(
                          cupertino
                              ? CupertinoIcons.arrow_down
                              : Icons.arrow_downward,
                          color: muted,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove milestone ${i + 1}',
                        onPressed: () => onRemove(i),
                        icon: Icon(
                          cupertino
                              ? CupertinoIcons.delete
                              : Icons.delete_outline,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        InlineActionButton(
          label: TaskFormCopy.addMilestone,
          icon: Icons.add,
          iosIcon: CupertinoIcons.add,
          onPressed: onAdd,
        ),
      ],
    );
  }
}
