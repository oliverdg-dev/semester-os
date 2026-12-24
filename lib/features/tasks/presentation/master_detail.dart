import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/adaptive_shell.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../subjects/application/subject_providers.dart';
import '../application/task_providers.dart';
import 'quick_add_sheet.dart';
import 'tasks_screen.dart';

/// The Tasks tab (RESPONSIVE_DESIGN §2, §3): [navigator] holds the list page
/// and, above it, the open form. On an expanded window the list moves out of
/// that navigator into a pane beside it. The navigator and the list both keep
/// their state across the move (GlobalKeys), so a resize loses neither typed
/// text, focus nor scroll position, and the same pushed page is the detail
/// pane on a wide window and a page with Back on a narrow one.
class TasksMasterDetail extends ConsumerStatefulWidget {
  const TasksMasterDetail({
    super.key,
    required this.route,
    required this.id,
    required this.navigatorKey,
    required this.navigator,
  });

  static const listWidth = 360.0;

  /// Under this the form is unusable (a drawer widened by large text beside a
  /// window just over 840), so the window keeps one pane.
  static const minDetailWidth = 200.0;

  /// Name and item id of the route on top of [navigator].
  final String? route;
  final String? id;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget navigator;

  @override
  ConsumerState<TasksMasterDetail> createState() => _TasksMasterDetailState();
}

class _TasksMasterDetailState extends ConsumerState<TasksMasterDetail> {
  final _listKey = GlobalKey();

  /// The layout in use and the one the window now asks for.
  bool? _twoPane;
  bool _wanted = false;
  TasksSegment _segment = TasksSegment.tasks;

  bool get _open => switch (widget.route) {
    Routes.taskNew ||
    Routes.taskEdit ||
    Routes.subjectNew ||
    Routes.subjectEdit => true,
    _ => false,
  };

  /// True when nothing is unsaved, or the student agrees to lose it.
  Future<bool> _mayLeave() async {
    final navigator = widget.navigatorKey.currentState;
    return navigator == null ||
        !UnsavedChangesGuard.hasUnsavedIn(navigator) ||
        await confirmDiscardChanges(context);
  }

  /// Shows [route] as the detail, in place of what is open.
  Future<void> _show(String route, {String? id}) async {
    if (route == widget.route && id == widget.id) return;
    if (!await _mayLeave() || !mounted) return;
    ref.read(undoRegistryProvider).expireAll();
    context.goNamed(route, pathParameters: {'id': ?id});
  }

  /// Closes the detail when it shows item [id], which is about to be deleted.
  /// False when the student keeps its unsaved edits.
  Future<bool> _release(String id) async {
    if (!_open || id != widget.id) return true;
    if (!await _mayLeave() || !mounted) return false;
    context.goNamed(Routes.tasks);
    // The page leaves in the next frame and expires any pending Undo as it
    // does: the deletion's Undo has to be offered after that.
    await WidgetsBinding.instance.endOfFrame;
    return true;
  }

  Future<void> _selectSegment(TasksSegment segment) async {
    if (segment == _segment) return;
    if (_open) {
      if (!await _mayLeave() || !mounted) return;
      context.goNamed(Routes.tasks);
    }
    setState(() => _segment = segment);
  }

  @override
  Widget build(BuildContext context) {
    // A route that names an item (a deep link, Back) sets the segment.
    _segment = switch (widget.route) {
      Routes.taskNew || Routes.taskEdit => TasksSegment.tasks,
      Routes.subjectNew || Routes.subjectEdit => TasksSegment.subjects,
      _ => _segment,
    };
    final width = ShellContentWidth.of(context);
    _wanted =
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.expanded &&
        width >=
            TasksMasterDetail.listWidth + 1 + TasksMasterDetail.minDetailWidth;
    final twoPane = _twoPane ??= _wanted;
    // The list moves between two places by its GlobalKey. The shell swaps its
    // own layout in the same frame as a resize, and Flutter cannot move both
    // at once across its build scopes (a framework assertion with a sheet, a
    // dialog or a pushed page on top), so the list follows one frame later.
    if (twoPane != _wanted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _twoPane != _wanted) setState(() => _twoPane = _wanted);
      });
    }
    // Two panes always get a width they cannot overflow in: the shell's (a
    // page covered by Settings or the timer can still be laid out at its old,
    // narrow one), and a fixed one for the frame before they are given up.
    final held = !twoPane
        ? null
        : _wanted
        ? width
        : TasksMasterDetail.listWidth * 2;
    // The empty detail of an empty list: nothing in the pane to stop on.
    final idle =
        twoPane &&
        !_open &&
        !TasksEmptyDetail.offers(ref, _segment == TasksSegment.subjects);
    return TasksPanes(
      twoPane: twoPane,
      segment: _segment,
      selectedId: _open ? widget.id : null,
      listKey: _listKey,
      show: _show,
      release: _release,
      selectSegment: _selectSegment,
      child: OverflowBox(
        alignment: AlignmentDirectional.topStart,
        minWidth: held,
        maxWidth: held,
        child: Row(
          children: [
            if (twoPane) ...[
              SizedBox(
                key: const ValueKey('list pane'),
                width: TasksMasterDetail.listWidth,
                child: _pane(
                  context,
                  removeRight: true,
                  child: KeyedSubtree(
                    key: _listKey,
                    child: const TasksScreen(),
                  ),
                ),
              ),
              const VerticalDivider(key: ValueKey('divider'), width: 1),
            ],
            Expanded(
              key: const ValueKey('detail pane'),
              child: _pane(
                context,
                removeLeft: twoPane,
                inPane: twoPane,
                child: Actions(
                  actions: {
                    NextFocusIntent: _LeaveEmptyPage<NextFocusIntent>(
                      (scope) => scope.nextFocus(),
                    ),
                    PreviousFocusIntent: _LeaveEmptyPage<PreviousFocusIntent>(
                      (scope) => scope.previousFocus(),
                    ),
                  },
                  // Its page's focus scope is not a stop either.
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    includeSemantics: false,
                    descendantsAreTraversable: !idle,
                    child: widget.navigator,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One side of the screen, with no inset on the edge it shares with the
  /// other side. Each side is read and tabbed through whole without more: the
  /// detail's routes are scopes of their own.
  Widget _pane(
    BuildContext context, {
    required Widget child,
    bool removeLeft = false,
    bool removeRight = false,
    bool inPane = true,
  }) => MediaQuery.removePadding(
    context: context,
    removeLeft: removeLeft,
    removeRight: removeRight,
    child: PaneScope(inPane: inPane, child: child),
  );
}

/// Tab and Shift+Tab out of a detail page with nothing to stop on (the empty
/// detail of an empty list). The page's focus scope takes the focus when it is
/// shown, and Flutter keeps it on a scope with nothing in it: hand it to the
/// enclosing scope and move from there.
class _LeaveEmptyPage<T extends Intent> extends Action<T> {
  _LeaveEmptyPage(this.move);

  final void Function(FocusScopeNode scope) move;

  @override
  void invoke(T intent) {
    final node = primaryFocus;
    if (node is FocusScopeNode && node.traversalDescendants.isEmpty) {
      final outer = node.enclosingScope!;
      node.unfocus();
      move(outer);
    } else if (node != null) {
      // As Flutter's own next and previous actions.
      intent is NextFocusIntent ? node.nextFocus() : node.previousFocus();
    }
  }
}

/// What the list and the detail need from the Tasks tab.
class TasksPanes extends InheritedWidget {
  const TasksPanes({
    super.key,
    required this.twoPane,
    required this.segment,
    required this.selectedId,
    required this.listKey,
    required this.show,
    required this.release,
    required this.selectSegment,
    required super.child,
  });

  final bool twoPane;
  final TasksSegment segment;

  /// The task or subject open in the detail.
  final String? selectedId;
  final GlobalKey listKey;
  final Future<void> Function(String route, {String? id}) show;
  final Future<bool> Function(String id) release;
  final Future<void> Function(TasksSegment) selectSegment;

  static TasksPanes of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TasksPanes>()!;

  @override
  bool updateShouldNotify(TasksPanes old) =>
      twoPane != old.twoPane ||
      segment != old.segment ||
      selectedId != old.selectedId;
}

/// The page under every form of the Tasks tab: the list itself on one pane,
/// the empty detail beside it on two.
class TasksRootPage extends StatelessWidget {
  const TasksRootPage({super.key});

  @override
  Widget build(BuildContext context) {
    final panes = TasksPanes.of(context);
    return panes.twoPane
        ? TasksEmptyDetail(subjects: panes.segment == TasksSegment.subjects)
        : KeyedSubtree(key: panes.listKey, child: const TasksScreen());
  }
}

/// The detail pane with nothing open (RESPONSIVE_DESIGN §3), also what it
/// shows when its item was deleted.
class TasksEmptyDetail extends ConsumerWidget {
  const TasksEmptyDetail({super.key, required this.subjects});

  final bool subjects;

  /// Whether it has a button: an empty list beside it offers the same action,
  /// and once is enough.
  static bool offers(WidgetRef ref, bool subjects) {
    final items = subjects
        ? ref.watch(subjectSummariesProvider).value
        : ref.watch(taskListProvider).value;
    return items?.isNotEmpty ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = offers(ref, subjects);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(pageGutter(context)),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: EmptyState(
              headline: subjects ? 'Select a subject' : 'Select a task',
              message: 'Its details show here.',
              actionLabel: !offer
                  ? null
                  : subjects
                  ? 'Add subject'
                  : 'Quick add',
              onAction: !offer
                  ? null
                  : () => subjects
                        ? TasksPanes.of(context).show(Routes.subjectNew)
                        : showQuickAdd(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// A list row that is open in the detail: a bar at its start edge and a fill,
/// so color is not the only mark. Its tap target also says "selected".
class SelectableRow extends StatelessWidget {
  const SelectableRow({
    super.key,
    required this.selected,
    required this.child,
    this.inset = false,
  });

  final bool selected;
  final Widget child;

  /// Keeps [child] clear of the bar, selected or not, so selecting moves
  /// nothing.
  final bool inset;

  static const barWidth = 4.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? scheme.surfaceContainerHighest : null,
        border: selected
            ? BorderDirectional(
                start: BorderSide(color: scheme.primary, width: barWidth),
              )
            : null,
      ),
      // The ink of the row's buttons paints above the fill.
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: inset ? Space.sm : 0),
          child: child,
        ),
      ),
    );
  }
}
