import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/domain/undo_token.dart';
import '../core/widgets/adaptive_shell.dart';
import '../features/availability/presentation/study_times_screen.dart';
import '../features/dashboard/presentation/today_screen.dart';
import '../features/insights/presentation/insights_screen.dart';
import '../features/planner/presentation/plan_screen.dart';
import '../features/planner/presentation/proposal_review_screen.dart';
import '../features/settings/presentation/planning_defaults_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/subjects/presentation/subject_form_screen.dart';
import '../features/tasks/domain/task_draft.dart';
import '../features/tasks/presentation/quick_add_sheet.dart';
import '../features/tasks/presentation/task_form_screen.dart';
import '../features/tasks/presentation/tasks_screen.dart';

/// Route names. Navigate by name, never by hard-coded path.
abstract final class Routes {
  static const today = 'today';
  static const plan = 'plan';
  static const tasks = 'tasks';
  static const insights = 'insights';

  /// Pages where the compact quick-add button shows (UX_FLOWS §1): Today and
  /// Plan. Tasks carries its own add action.
  static const quickAddRoots = ['/today', '/plan'];

  /// Top-level destinations in navigation order.
  static const branches = [today, plan, tasks, insights];

  /// Settings opens inside the current tab, so the tab bar or rail stays
  /// visible and Back returns to where the student was.
  static String settings(String branch) => '$branch.settings';
  static String about(String branch) => '$branch.settings.about';
  static String planningDefaults(String branch) => '$branch.settings.planning';

  /// Study times: reached from Settings, from the Plan tab's empty state and
  /// from the proposal review, always inside the current tab so Back returns
  /// to where the student came from.
  static String studyTimes(String branch) => '$branch.studyTimes';

  /// The proposal review, pushed inside the Plan tab on compact and medium
  /// windows (expanded windows show it as a side panel instead).
  static const planReview = 'plan.review';

  /// Editing a task from Today's "Next deadlines" stays inside the Today tab.
  static const todayTaskEdit = 'today.task.edit';

  // Forms pushed inside the Tasks tab (UX_FLOWS §1).
  static const taskNew = 'tasks.task.new';
  static const taskEdit = 'tasks.task.edit';
  static const subjectNew = 'tasks.subject.new';
  static const subjectEdit = 'tasks.subject.edit';

  /// Settings route of the tab that [context] belongs to.
  static String settingsHere(BuildContext context) =>
      settings(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// Planning defaults route of the tab that [context] belongs to.
  static String planningDefaultsHere(BuildContext context) => planningDefaults(
    branches[StatefulNavigationShell.of(context).currentIndex],
  );

  /// Study times route of the tab that [context] belongs to.
  static String studyTimesHere(BuildContext context) =>
      studyTimes(branches[StatefulNavigationShell.of(context).currentIndex]);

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

/// A pushed page as a Material page, so it uses the platform's transition: the
/// iOS slide with its edge-swipe back, Android's page transition and
/// predictive back. go_router picks the page type by looking for the
/// `material_ui` package's `MaterialApp`; this app's `MaterialApp` comes from
/// `package:flutter/material.dart`, so without this go_router falls back to a
/// page with no transition and no back gesture. test/app/navigation_gesture_test.dart
/// fails if a pushed page loses its transition.
Page<void> _page(GoRouterState state, Widget child) => MaterialPage<void>(
  key: state.pageKey,
  name: state.name,
  arguments: state.extra,
  restorationId: state.pageKey.value,
  child: child,
);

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
      path: 'study-times',
      name: Routes.studyTimes(name),
      pageBuilder: (_, state) => _page(state, const StudyTimesScreen()),
    ),
    GoRoute(
      path: 'settings',
      name: Routes.settings(name),
      pageBuilder: (_, state) => _page(state, const SettingsScreen()),
      routes: [
        GoRoute(
          path: 'planning',
          name: Routes.planningDefaults(name),
          pageBuilder: (_, state) =>
              _page(state, const PlanningDefaultsScreen()),
        ),
        GoRoute(
          path: 'about',
          name: Routes.about(name),
          pageBuilder: (_, state) =>
              _page(state, const AboutDiagnosticsScreen()),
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
          onQuickAdd: () => showQuickAdd(context),
          // The compact button floats over the roots of Today and Plan only:
          // Tasks has its own add action (which is quick add too), and a
          // pushed page (Settings, a form) is not a place to start a new task.
          showCompactQuickAdd: Routes.quickAddRoots.contains(state.uri.path),
          child: navigationShell,
        ),
        branches: [
          StatefulShellBranch(
            observers: observers(),
            routes: [
              _branchRoute(
                Routes.today,
                const TodayScreen(),
                extra: [
                  GoRoute(
                    path: 'task/:id',
                    name: Routes.todayTaskEdit,
                    pageBuilder: (_, state) => _page(
                      state,
                      TaskFormScreen(taskId: state.pathParameters['id']),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            observers: observers(),
            routes: [
              _branchRoute(
                Routes.plan,
                const PlanScreen(),
                extra: [
                  GoRoute(
                    path: 'review',
                    name: Routes.planReview,
                    pageBuilder: (_, state) =>
                        _page(state, const ProposalReviewScreen()),
                  ),
                ],
              ),
            ],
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
                    // "More options" from quick add passes what was entered.
                    pageBuilder: (_, state) => _page(
                      state,
                      TaskFormScreen(draft: state.extra as TaskDraft?),
                    ),
                  ),
                  GoRoute(
                    path: 'task/:id',
                    name: Routes.taskEdit,
                    pageBuilder: (_, state) => _page(
                      state,
                      TaskFormScreen(taskId: state.pathParameters['id']),
                    ),
                  ),
                  GoRoute(
                    path: 'subject/new',
                    name: Routes.subjectNew,
                    pageBuilder: (_, state) =>
                        _page(state, const SubjectFormScreen()),
                  ),
                  GoRoute(
                    path: 'subject/:id',
                    name: Routes.subjectEdit,
                    pageBuilder: (_, state) => _page(
                      state,
                      SubjectFormScreen(subjectId: state.pathParameters['id']),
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
