import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/domain/undo_token.dart';
import '../core/widgets/adaptive_shell.dart';
import '../core/widgets/unsaved_changes_guard.dart';
import '../features/availability/presentation/study_times_screen.dart';
import '../features/backup/presentation/backup_screen.dart';
import '../features/dashboard/presentation/today_screen.dart';
import '../features/insights/presentation/insights_screen.dart';
import '../features/insights/presentation/weekly_review_screen.dart';
import '../features/onboarding/application/onboarding_providers.dart';
import '../features/onboarding/presentation/onboarding_screens.dart';
import '../features/planner/presentation/plan_screen.dart';
import '../features/planner/presentation/proposal_review_screen.dart';
import '../features/reminders/presentation/reminders_screen.dart';
import '../features/sessions/presentation/mini_session_bar.dart';
import '../features/sessions/presentation/session_detail_screen.dart';
import '../features/sessions/presentation/session_edit_time_screen.dart';
import '../features/sessions/presentation/session_timer_screen.dart';
import '../features/sessions/presentation/working_session_builder.dart';
import '../features/settings/presentation/developer_screen.dart';
import '../features/settings/presentation/planning_defaults_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/subjects/presentation/subject_form_screen.dart';
import '../features/tasks/domain/task_draft.dart';
import '../features/tasks/presentation/master_detail.dart';
import '../features/tasks/presentation/quick_add_sheet.dart';
import '../features/tasks/presentation/task_form_screen.dart';

/// Route names. Navigate by name, never by hard-coded path.
abstract final class Routes {
  static const today = 'today';
  static const plan = 'plan';
  static const tasks = 'tasks';
  static const insights = 'insights';

  /// First-run onboarding (UX_FLOWS §2): a flow of its own, outside the tabs.
  static const onboarding = 'onboarding';
  static const onboardingStudyTimes = 'onboarding.studyTimes';
  static const onboardingCustom = 'onboarding.studyTimes.custom';
  static const onboardingRhythm = 'onboarding.rhythm';
  static const onboardingLimits = 'onboarding.limits';

  /// Pages where the compact quick-add button shows (UX_FLOWS §1): Today and
  /// Plan. Tasks carries its own add action.
  static const quickAddRoots = ['/today', '/plan'];

  /// Top-level destinations in navigation order.
  static const branches = [today, plan, tasks, insights];

  /// Settings opens inside the current tab, so the tab bar or rail stays
  /// visible and Back returns to where the student was.
  static String settings(String branch) => '$branch.settings';
  static String about(String branch) => '$branch.settings.about';
  static String backup(String branch) => '$branch.settings.backup';
  static String reminders(String branch) => '$branch.settings.reminders';
  static String planningDefaults(String branch) => '$branch.settings.planning';

  /// Debug builds only: the route does not exist otherwise.
  static String developer(String branch) => '$branch.settings.developer';

  /// Study times: reached from Settings, from the Plan tab's empty state and
  /// from the proposal review, always inside the current tab so Back returns
  /// to where the student came from.
  static String studyTimes(String branch) => '$branch.studyTimes';

  /// The session timer and a session's detail (and its Edit time form), pushed
  /// inside the current tab like Settings, so the navigation stays visible and
  /// Back returns to where the student was. The mini session bar is hidden on
  /// the timer ([isTimerPath]).
  static String timer(String branch) => '$branch.timer';
  static String sessionDetail(String branch) => '$branch.session';
  static String sessionEdit(String branch) => '$branch.session.edit';

  /// Whether [path] is a timer page: the mini session bar would only repeat it.
  static bool isTimerPath(String path) => path.endsWith('/timer');

  /// The proposal review, pushed inside the Plan tab on compact and medium
  /// windows (expanded windows show it as a side panel instead).
  static const planReview = 'plan.review';

  /// Editing a task from Today's "Next deadlines" stays inside the Today tab.
  static const todayTaskEdit = 'today.task.edit';

  /// The same from Insights' deadline rows.
  static const insightsTaskEdit = 'insights.task.edit';

  /// The weekly review, pushed inside the tab it was opened from (Plan or
  /// Today).
  static const planWeeklyReview = 'plan.weekly';
  static const todayWeeklyReview = 'today.weekly';
  static const insightsWeeklyReview = 'insights.weekly';

  /// The new-task form over the tab that is showing, for "More options" asked
  /// from anywhere but the Tasks list and its forms.
  static String taskAdd(String branch) => '$branch.task.add';

  /// Where "More options" opens: in the Tasks list's own navigator (the pane,
  /// on an expanded window) when that is what is showing, otherwise over the
  /// current tab, which it keeps.
  static String newTaskFrom(GoRouter router) {
    final top = router.routerDelegate.currentConfiguration.last;
    final name = top.route.name;
    if (const [
      tasks,
      taskNew,
      taskEdit,
      subjectNew,
      subjectEdit,
    ].contains(name)) {
      return taskNew;
    }
    return taskAdd(top.matchedLocation.split('/')[1]);
  }

  /// Whether the Tasks list's own navigator has a form with unsaved edits.
  static bool hasUnsavedTaskForm(GoRouter router) {
    for (final shell
        in router.configuration.routes.whereType<StatefulShellRoute>()) {
      for (final route
          in shell.branches[branches.indexOf(tasks)].routes
              .whereType<ShellRoute>()) {
        final navigator = route.navigatorKey.currentState;
        if (navigator != null && UnsavedChangesGuard.hasUnsavedIn(navigator)) {
          return true;
        }
      }
    }
    return false;
  }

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

  /// Timer route of the tab that [context] belongs to.
  static String timerHere(BuildContext context) =>
      timer(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// Session detail route of the tab that [context] belongs to.
  static String sessionDetailHere(BuildContext context) =>
      sessionDetail(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// Opens the detail of session [id] inside the current tab.
  static Future<void> openSession(BuildContext context, String id) =>
      GoRouter.of(
        context,
      ).pushNamed<void>(sessionDetailHere(context), pathParameters: {'id': id});

  /// Backup route of the tab that [context] belongs to.
  static String backupHere(BuildContext context) =>
      backup(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// Reminders route of the tab that [context] belongs to.
  static String remindersHere(BuildContext context) =>
      reminders(branches[StatefulNavigationShell.of(context).currentIndex]);

  /// Developer route of the tab that [context] belongs to.
  static String developerHere(BuildContext context) =>
      developer(branches[StatefulNavigationShell.of(context).currentIndex]);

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

/// [over] is the branch's navigator when [screen]'s own pages live in a nested
/// one (Tasks): the pages every tab shares cover the whole tab. Their own
/// children need it too: without it a child goes to the nested navigator,
/// underneath its parent, and is never seen.
GoRoute _branchRoute(
  String name,
  Widget screen, {
  List<RouteBase> extra = const [],
  GlobalKey<NavigatorState>? over,
}) => GoRoute(
  path: '/$name',
  name: name,
  builder: (_, _) => screen,
  routes: [
    ...extra,
    GoRoute(
      parentNavigatorKey: over,
      path: 'add-task',
      name: Routes.taskAdd(name),
      pageBuilder: (_, state) =>
          _page(state, TaskFormScreen(draft: state.extra as TaskDraft?)),
    ),
    GoRoute(
      parentNavigatorKey: over,
      path: 'study-times',
      name: Routes.studyTimes(name),
      pageBuilder: (_, state) => _page(state, const StudyTimesScreen()),
    ),
    GoRoute(
      parentNavigatorKey: over,
      path: 'timer',
      name: Routes.timer(name),
      pageBuilder: (_, state) => _page(state, const SessionTimerScreen()),
    ),
    GoRoute(
      parentNavigatorKey: over,
      path: 'session/:id',
      name: Routes.sessionDetail(name),
      pageBuilder: (_, state) =>
          _page(state, SessionDetailScreen(id: state.pathParameters['id']!)),
      routes: [
        GoRoute(
          parentNavigatorKey: over,
          path: 'edit',
          name: Routes.sessionEdit(name),
          pageBuilder: (_, state) => _page(
            state,
            SessionEditTimeScreen(id: state.pathParameters['id']!),
          ),
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: over,
      path: 'settings',
      name: Routes.settings(name),
      pageBuilder: (_, state) => _page(state, const SettingsScreen()),
      routes: [
        GoRoute(
          parentNavigatorKey: over,
          path: 'planning',
          name: Routes.planningDefaults(name),
          pageBuilder: (_, state) =>
              _page(state, const PlanningDefaultsScreen()),
        ),
        GoRoute(
          parentNavigatorKey: over,
          path: 'backup',
          name: Routes.backup(name),
          pageBuilder: (_, state) => _page(state, const BackupScreen()),
        ),
        GoRoute(
          parentNavigatorKey: over,
          path: 'reminders',
          name: Routes.reminders(name),
          pageBuilder: (_, state) => _page(state, const RemindersScreen()),
        ),
        GoRoute(
          parentNavigatorKey: over,
          path: 'about',
          name: Routes.about(name),
          pageBuilder: (_, state) =>
              _page(state, const AboutDiagnosticsScreen()),
        ),
        if (kDebugMode)
          GoRoute(
            parentNavigatorKey: over,
            path: 'developer',
            name: Routes.developer(name),
            pageBuilder: (_, state) => _page(state, const DeveloperScreen()),
          ),
      ],
    ),
  ],
);

/// The onboarding flow. Each step is a pushed route, so Back (the iOS edge
/// swipe, the bar's Back, Android's system Back) retraces the steps.
final _onboardingRoute = GoRoute(
  path: '/onboarding',
  name: Routes.onboarding,
  pageBuilder: (_, state) => _page(state, const OnboardingWelcomeScreen()),
  routes: [
    GoRoute(
      path: 'study-times',
      name: Routes.onboardingStudyTimes,
      pageBuilder: (_, state) =>
          _page(state, const OnboardingStudyTimesScreen()),
      routes: [
        GoRoute(
          path: 'custom',
          name: Routes.onboardingCustom,
          pageBuilder: (_, state) =>
              _page(state, const OnboardingCustomTimesScreen()),
        ),
      ],
    ),
    GoRoute(
      path: 'rhythm',
      name: Routes.onboardingRhythm,
      pageBuilder: (_, state) => _page(state, const OnboardingRhythmScreen()),
    ),
    GoRoute(
      path: 'limits',
      name: Routes.onboardingLimits,
      pageBuilder: (_, state) => _page(state, const OnboardingLimitsScreen()),
    ),
  ],
);

/// The one way to jump to a tab's root from inside the app. Going there
/// removes the tab's pages without popping them, so a form with unsaved edits
/// among them is asked about first; "Keep editing" goes nowhere. [onGo] runs
/// once leaving is settled and names the location, when it is not the root.
Future<void> goToTabRoot(
  GoRouter router,
  String tab, {
  String Function()? onGo,
  Map<String, String> pathParameters = const {},
}) async {
  // Null without the tab shell (a bare router in a test).
  final branch = router.configuration.routes
      .whereType<StatefulShellRoute>()
      .firstOrNull
      ?.branches[Routes.branches.indexOf(tab)];
  if (!await _mayEmpty(router, branch)) return;
  router.goNamed(onGo?.call() ?? tab, pathParameters: pathParameters);
}

/// False when the student keeps an unsaved form on a page of [tab].
Future<bool> _mayEmpty(GoRouter router, StatefulShellBranch? tab) async =>
    tab == null ||
    !_hasUnsaved(tab) ||
    await confirmDiscardChanges(
      router.routerDelegate.navigatorKey.currentContext!,
    );

/// A form with unsaved edits on one of [tab]'s pages, nested ones included.
bool _hasUnsaved(StatefulShellBranch tab) =>
    [
      tab.navigatorKey,
      for (final route in tab.routes.whereType<ShellRoute>())
        route.navigatorKey,
    ].any((key) {
      final navigator = key.currentState;
      return navigator != null && UnsavedChangesGuard.hasUnsavedIn(navigator);
    });

/// The app's routes. [undo] is the registry whose pending Undo expires on
/// navigation and tab changes. While [gate] says onboarding is needed, the
/// app opens it (at the study times step when it was started before) and
/// every other location is redirected to it, so a tab cannot be entered by
/// deep link or Back before the first run is over; once the gate is released
/// the onboarding locations lead to Today.
GoRouter buildRouter({UndoRegistry? undo, OnboardingGate? gate}) {
  List<NavigatorObserver> observers() => [
    if (undo != null) UndoExpiryObserver(undo),
  ];
  final needed = gate?.needed ?? false;
  final tasksTab = GlobalKey<NavigatorState>();
  final tasksDetail = GlobalKey<NavigatorState>();
  final router = GoRouter(
    initialLocation: !needed
        ? '/${Routes.today}'
        : gate!.resume
        ? '/onboarding/study-times'
        : '/onboarding',
    observers: observers(),
    refreshListenable: gate,
    redirect: gate == null
        ? null
        : (context, state) {
            final inFlow = state.uri.path.startsWith('/onboarding');
            if (gate.needed && !inFlow) return '/onboarding';
            if (!gate.needed && inFlow) return '/${Routes.today}';
            return null;
          },
    routes: [
      _onboardingRoute,
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          // On every tab and pushed page while a session is in progress, except
          // where the same actions are already on screen: Today's next-action
          // block and the timer. It opens the timer in the tab that is showing.
          final bar =
              state.uri.path == '/${Routes.today}' ||
                  Routes.isTimerPath(state.uri.path)
              ? null
              : MiniSessionBar(
                  onOpen: () => GoRouter.of(context).pushNamed<void>(
                    Routes.timer(Routes.branches[navigationShell.currentIndex]),
                  ),
                );
          // The bar's own rule for what to show, so that a snackbar keeps room
          // for it exactly while it shows.
          return WorkingSessionBuilder(
            ticks: false,
            builder: (context, now, working, loaded) => AdaptiveShell(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: (index) async {
                final again = index == navigationShell.currentIndex;
                // Tapping the open tab again goes to its root.
                if (again &&
                    !await _mayEmpty(
                      GoRouter.of(context),
                      navigationShell.route.branches[index],
                    )) {
                  return;
                }
                undo?.expireAll();
                navigationShell.goBranch(index, initialLocation: again);
              },
              onQuickAdd: () => showQuickAdd(context),
              // The compact button floats over the roots of Today and Plan only:
              // Tasks has its own add action (which is quick add too), and a
              // pushed page (Settings, a form) is not a place to start a new task.
              showCompactQuickAdd: Routes.quickAddRoots.contains(
                state.uri.path,
              ),
              sessionBar: bar,
              sessionRoom: bar == null || working == null
                  ? 0
                  : MiniSessionBar.maxHeightIn(context),
              child: navigationShell,
            ),
          );
        },
        branches: [
          StatefulShellBranch(
            observers: observers(),
            routes: [
              _branchRoute(
                Routes.today,
                const TodayScreen(),
                extra: [
                  GoRoute(
                    path: 'weekly-review',
                    name: Routes.todayWeeklyReview,
                    pageBuilder: (_, state) =>
                        _page(state, const WeeklyReviewScreen()),
                  ),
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
                    path: 'weekly-review',
                    name: Routes.planWeeklyReview,
                    pageBuilder: (_, state) =>
                        _page(state, const WeeklyReviewScreen()),
                  ),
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
            navigatorKey: tasksTab,
            observers: observers(),
            routes: [
              // The list and its forms share one navigator, which is the
              // detail pane on an expanded window (RESPONSIVE_DESIGN §3).
              ShellRoute(
                navigatorKey: tasksDetail,
                observers: observers(),
                pageBuilder: (_, state, navigator) => _page(
                  state,
                  TasksMasterDetail(
                    route: state.topRoute?.name,
                    id: state.pathParameters['id'],
                    navigatorKey: tasksDetail,
                    navigator: navigator,
                  ),
                ),
                routes: [
                  _branchRoute(
                    Routes.tasks,
                    const TasksRootPage(),
                    over: tasksTab,
                    extra: [
                      GoRoute(
                        path: 'task/new',
                        name: Routes.taskNew,
                        // "More options" from quick add passes what was
                        // entered.
                        pageBuilder: (_, state) => _page(
                          state,
                          TaskFormScreen(draft: state.extra as TaskDraft?),
                        ),
                      ),
                      // Keyed by id: picking another task reuses the page,
                      // and one already read (Today's form has it) would
                      // otherwise keep the old task's text.
                      GoRoute(
                        path: 'task/:id',
                        name: Routes.taskEdit,
                        pageBuilder: (_, state) {
                          final id = state.pathParameters['id']!;
                          return _page(
                            state,
                            TaskFormScreen(key: ValueKey(id), taskId: id),
                          );
                        },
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
                          SubjectFormScreen(
                            subjectId: state.pathParameters['id'],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            observers: observers(),
            routes: [
              _branchRoute(
                Routes.insights,
                const InsightsScreen(),
                extra: [
                  GoRoute(
                    path: 'weekly-review',
                    name: Routes.insightsWeeklyReview,
                    pageBuilder: (_, state) =>
                        _page(state, const WeeklyReviewScreen()),
                  ),
                  GoRoute(
                    path: 'task/:id',
                    name: Routes.insightsTaskEdit,
                    pageBuilder: (_, state) => _page(
                      state,
                      TaskFormScreen(taskId: state.pathParameters['id']),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  if (undo != null) {
    // A jump to another tab or to a tab's root ("Open Plan", "Go to Today")
    // can show a page that already exists, which no observer hears of.
    var last = '';
    router.routerDelegate.addListener(() {
      final matches = router.routerDelegate.currentConfiguration;
      final here = matches.isEmpty ? '' : matches.last.matchedLocation;
      if (here != last) undo.expireAll();
      last = here;
    });
  }
  return router;
}
