import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../core/domain/undo_token.dart';
import '../core/widgets/adaptive_shell.dart';
import '../features/dashboard/presentation/today_screen.dart';
import '../features/insights/presentation/insights_screen.dart';
import '../features/planner/presentation/plan_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/subjects/presentation/subject_form_screen.dart';
import '../features/tasks/presentation/task_form_screen.dart';
import '../features/tasks/presentation/tasks_screen.dart';

/// Route names. Navigate by name, never by hard-coded path.
abstract final class Routes {
  static const today = 'today';
  static const plan = 'plan';
  static const tasks = 'tasks';
  static const insights = 'insights';

  /// Top-level destinations in navigation order.
  static const branches = [today, plan, tasks, insights];

  /// Settings opens inside the current tab, so the tab bar or rail stays
  /// visible and Back returns to where the student was.
  static String settings(String branch) => '$branch.settings';
  static String about(String branch) => '$branch.settings.about';

  // Forms pushed inside the Tasks tab (UX_FLOWS §1).
  static const taskNew = 'tasks.task.new';
  static const taskEdit = 'tasks.task.edit';
  static const subjectNew = 'tasks.subject.new';
  static const subjectEdit = 'tasks.subject.edit';

  /// Settings route of the tab that [context] belongs to.
  static String settingsHere(BuildContext context) =>
      settings(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// About route of the tab that [context] belongs to.
  static String aboutHere(BuildContext context) =>
      about(branches[StatefulNavigationShell.of(context).currentIndex]);
}

/// Expires the pending Undo whenever a route is pushed, popped or replaced:
/// an Undo is valid until navigation (ARCHITECTURE §8).
class UndoExpiryObserver extends NavigatorObserver {
  UndoExpiryObserver(this.registry);

  final UndoRegistry registry;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      registry.expireAll();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      registry.expireAll();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      registry.expireAll();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      registry.expireAll();
}

GoRoute _branchRoute(
  String name,
  Widget screen, {
  List<RouteBase> extra = const [],
}) => GoRoute(
  path: '/$name',
  name: name,
  builder: (_, _) => screen,
  routes: [
    ...extra,
    GoRoute(
      path: 'settings',
      name: Routes.settings(name),
      builder: (_, _) => const SettingsScreen(),
      routes: [
        GoRoute(
          path: 'about',
          name: Routes.about(name),
          builder: (_, _) => const AboutDiagnosticsScreen(),
        ),
      ],
    ),
  ],
);

/// The app's routes. [undo] is the registry whose pending Undo expires on
/// navigation and tab changes.
GoRouter buildRouter({UndoRegistry? undo}) {
  List<NavigatorObserver> observers() => [
    if (undo != null) UndoExpiryObserver(undo),
  ];
  return GoRouter(
    initialLocation: '/${Routes.today}',
    observers: observers(),
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AdaptiveShell(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (index) {
            undo?.expireAll();
            navigationShell.goBranch(
              index,
              initialLocation: index == navigationShell.currentIndex,
            );
          },
          child: navigationShell,
        ),
        branches: [
          StatefulShellBranch(
            observers: observers(),
            routes: [_branchRoute(Routes.today, const TodayScreen())],
          ),
          StatefulShellBranch(
            observers: observers(),
            routes: [_branchRoute(Routes.plan, const PlanScreen())],
          ),
          StatefulShellBranch(
            observers: observers(),
            routes: [
              _branchRoute(
                Routes.tasks,
                const TasksScreen(),
                extra: [
                  GoRoute(
                    path: 'task/new',
                    name: Routes.taskNew,
                    builder: (_, _) => const TaskFormScreen(),
                  ),
                  GoRoute(
                    path: 'task/:id',
                    name: Routes.taskEdit,
                    builder: (_, state) =>
                        TaskFormScreen(taskId: state.pathParameters['id']),
                  ),
                  GoRoute(
                    path: 'subject/new',
                    name: Routes.subjectNew,
                    builder: (_, _) => const SubjectFormScreen(),
                  ),
                  GoRoute(
                    path: 'subject/:id',
                    name: Routes.subjectEdit,
                    builder: (_, state) => SubjectFormScreen(
                      subjectId: state.pathParameters['id'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            observers: observers(),
            routes: [_branchRoute(Routes.insights, const InsightsScreen())],
          ),
        ],
      ),
    ],
  );
}
