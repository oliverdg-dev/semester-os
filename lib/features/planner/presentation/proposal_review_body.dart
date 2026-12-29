import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/attention_banner.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/subject_swatch.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../availability/domain/availability.dart';
import '../../sessions/application/session_placement.dart';
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/session_allows.dart';
import '../../sessions/domain/study_session.dart';
import '../../sessions/presentation/session_actions.dart';
import '../../sessions/presentation/session_copy.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/plan_providers.dart';
import '../application/proposal_review.dart';
import '../domain/plan_attention.dart';
import '../domain/proposal_view.dart';
import '../domain/stored_reasons.dart';
import 'plan_copy.dart';
import 'why_here.dart';

/// The content of the proposal review (UX_FLOWS §6), shared by the full-screen
/// route (compact, medium) and the side panel (expanded). Top to bottom: what
/// went wrong with the proposal, the summary, "Doesn't fit", "Planned later",
/// "Conflicts" (all above Accept, so nothing is hidden when the student
/// decides) and the week groups (collapsed, "Why here?" on each session); under
/// the scroll, pinned, Accept with Reject ("Not now" on a first plan). Nothing
/// here writes until Accept; leaving drops the proposal.
///
/// Every block pads itself with the page gutter and the top gap; the iOS
/// grouped sections do both on their own. The column adds neither, so no
/// sibling is inset twice.
class ProposalReviewBody extends ConsumerStatefulWidget {
  const ProposalReviewBody({super.key});

  @override
  ConsumerState<ProposalReviewBody> createState() => _ProposalReviewBodyState();
}

class _ProposalReviewBodyState extends ConsumerState<ProposalReviewBody> {
  /// Sessions whose Unpin or Remove is running.
  final _unpinning = <String>{};

  /// [acknowledge] is "Close" on a plan that changes nothing: the same commit,
  /// with nothing to announce.
  Future<void> _accept({bool acknowledge = false}) async {
    try {
      final done = await ref.read(proposalReviewProvider.notifier).accept();
      if (done && !acknowledge && mounted) {
        showConfirmationSnackBar(context, PlanCopy.planUpdated);
      }
    } on Object catch (error, stack) {
      // The write failed and rolled back: the proposal stays, Accept works
      // again, and the old sessions are untouched.
      if (mounted) reportFailure(context, ref, error, stack);
    }
  }

  Future<void> _unpin(String sessionId) async {
    setState(() => _unpinning.add(sessionId));
    try {
      await ref.read(sessionServiceProvider).setPinned(sessionId, false);
      // The plan changed under the proposal: build it again.
      await ref.read(proposalReviewProvider.notifier).generate();
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _unpinning.remove(sessionId));
    }
  }

  /// Removes a conflicting session after asking, then builds the proposal
  /// again (as after Unpin): the plan changed under it.
  Future<void> _remove(StudySession session, String title, String when) async {
    setState(() => _unpinning.add(session.id));
    try {
      final removed = await SessionActions(
        context,
        ref,
        (_) => title,
      ).remove(session, when: when);
      if (removed) await ref.read(proposalReviewProvider.notifier).generate();
    } finally {
      if (mounted) setState(() => _unpinning.remove(session.id));
    }
  }

  /// Opens a begun session's detail (Resume, Complete, Skip) on top of the
  /// review: it cannot be unpinned or removed. When it changed meanwhile the
  /// proposal is built again.
  Future<void> _openSession(String sessionId) async {
    Object? read() {
      for (final s in ref.read(studySessionsProvider).value ?? const []) {
        if (s.id == sessionId) {
          return (s.status, s.startedAt, s.accumulatedSeconds);
        }
      }
      return null;
    }

    final before = read();
    await Routes.openSession(context, sessionId);
    if (!mounted || read() == before) return;
    await ref.read(proposalReviewProvider.notifier).generate();
  }

  /// Opens the study-times editor on top of the review. Back returns here;
  /// when study times or busy times changed meanwhile the proposal no longer
  /// matches them, so it is built again (as after Unpin).
  Future<void> _addStudyTime() async {
    Set<String> read() => {
      ...windowFingerprint(ref.read(studyWindowsProvider).value ?? const []),
      ...busyFingerprint(ref.read(busyTimesProvider).value ?? const []),
    };
    final before = read();
    await context.pushNamed<void>(Routes.studyTimesHere(context));
    if (!mounted) return;
    final after = read();
    if (before.length == after.length && before.containsAll(after)) return;
    await ref.read(proposalReviewProvider.notifier).generate();
  }

  @override
  Widget build(BuildContext context) {
    final review = ref.watch(proposalReviewProvider);
    final proposal = review.proposal;
    if (proposal == null) return const SizedBox.shrink();

    final zone = ref.watch(zoneConverterProvider);
    final weekStartDay =
        ref.watch(planningDefaultsProvider).value?.weekStartDay ??
        PlanningDefaults.standard.weekStartDay;
    final view = buildProposalView(
      proposal,
      zone: zone,
      weekStartDay: weekStartDay,
    );
    final today = zone
        .fromInstant(ref.watch(clockProvider).now().millisecondsSinceEpoch)
        .date;
    final items = ref.watch(taskListProvider).value ?? const <TaskListItem>[];
    final tasks = {for (final i in items) i.task.id: i};
    final sessions = <String, StudySession>{
      for (final s
          in ref.watch(studySessionsProvider).value ?? const <StudySession>[])
        s.id: s,
    };
    final committing = ref.watch(planCommittingProvider);
    final generating = ref.watch(planGeneratingProvider);
    final failure = review.refusal ?? review.generationFailure;
    final lookup = _Ctx(
      tasks: tasks,
      sessions: sessions,
      busyTimes: ref.watch(busyTimesProvider).value,
      today: today,
      weekStartDay: weekStartDay,
      singleWeek: view.weeks.length == 1,
      firstPlan: review.firstPlan,
    );

    final blocked = generating || _unpinning.isNotEmpty;
    final actions = Wrap(
      spacing: Space.lg,
      runSpacing: Space.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (view.canAccept)
          AppButton.filled(
            label: PlanCopy.accept,
            onPressed: committing || blocked || review.refusal != null
                ? null
                : _accept,
          ),
        AppButton.text(
          // "Close" on a fresh plan that changes nothing acknowledges it:
          // Accept writes only that. A stale one, one whose write failed, and
          // leaving any other way, write nothing.
          label: !view.canAccept
              ? PlanCopy.close
              : review.firstPlan
              ? PlanCopy.notNow
              : PlanCopy.reject,
          onPressed:
              view.canAccept || blocked || failure != null || review.writeFailed
              ? ref.read(proposalReviewProvider.notifier).dismiss
              : committing
              ? null
              : () => _accept(acknowledge: true),
        ),
      ],
    );

    // The content scrolls; the decision stays in view under it (read after
    // the warnings, which come first).
    if (failure == null) {
      ref.read(bannerAnnouncementsProvider).forget(BannerSubject.reviewFailure);
    }
    return LayoutBuilder(
      // With next to no room (a snackbar on a short window at large text) a
      // pinned bar would show a slice of a button: the actions then close the
      // scroll instead.
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: Space.xl),
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: Space.maxContentWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (failure != null)
                        _Block(
                          child: AttentionBanner(
                            subject: BannerSubject.reviewFailure,
                            title: failure.userMessage,
                            message: 'Error code ${failure.code}',
                            actionLabel: review.refusal != null
                                ? PlanCopy.regenerate
                                : PlanCopy.retry,
                            busy: generating,
                            onAction: () => ref
                                .read(proposalReviewProvider.notifier)
                                .generate(),
                          ),
                        ),
                      _Block(
                        child: _Summary(
                          view: view,
                          firstPlan: review.firstPlan,
                        ),
                      ),
                      ..._warnings(view, lookup),
                      for (final week in view.weeks) _weekGroup(week, lookup),
                      if (box.maxHeight < _pinnedRoom) _Block(child: actions),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (box.maxHeight >= _pinnedRoom)
            _ActionBar(maxHeight: box.maxHeight * _barShare, child: actions),
        ],
      ),
    );
  }

  /// "Doesn't fit", "Planned later" and "Conflicts", in that order.
  List<Widget> _warnings(ProposalView view, _Ctx c) {
    final termEnd = _latestOpenDeadline(c.tasks);
    String title(String key) =>
        c.tasks[key]?.task.title ?? PlanCopy.unknownTask;
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    final capacity = context.semantic.capacity;
    // One "Add study time" per section, whatever the number of rows.
    final wantsStudyTime =
        view.doesntFit.isNotEmpty ||
        view.capacityWarnings.any((w) => w is sched.TermOverload);
    final attention = context.semantic.attention;
    IconData warn() =>
        ios ? CupertinoIcons.exclamationmark_triangle : Icons.warning_amber;

    return [
      if (view.doesntFit.isNotEmpty || view.capacityWarnings.isNotEmpty)
        _RowGroup(
          // A day over its limit alone: all the work fits.
          header:
              view.doesntFit.isEmpty &&
                  !view.capacityWarnings.any((w) => w is sched.TermOverload)
              ? null
              : PlanCopy.doesntFitHeader,
          children: [
            for (final item in view.doesntFit)
              _WarningRow(
                icon: warn(),
                color: capacity,
                title: title(item.taskKey),
                label: PlanCopy.unscheduledLabel(item),
                detail: PlanCopy.unscheduledDetail(
                  item,
                  deadline: c.tasks[item.taskKey]?.task.deadline.date,
                ),
              ),
            for (final w in view.capacityWarnings)
              _WarningRow(
                icon: w is sched.OverloadedDay
                    ? (ios ? CupertinoIcons.calendar : Icons.view_day)
                    : warn(),
                color: capacity,
                label: PlanCopy.capacityLabel(w, termEnd: termEnd),
                spokenLabel: spokenDurations(
                  PlanCopy.capacityLabel(w, termEnd: termEnd),
                ),
                detail: w is sched.OverloadedDay
                    ? formatCivilDate(PlanCopy.civil(w.date))
                    : null,
              ),
            if (wantsStudyTime)
              _RowFrame(
                child: AppButton.text(
                  label: PlanCopy.addStudyTime,
                  onPressed: _addStudyTime,
                ),
              ),
          ],
        ),
      if (view.plannedLater.isNotEmpty)
        _RowGroup(
          header: PlanCopy.plannedLaterHeader,
          children: [
            for (final item in view.plannedLater)
              _WarningRow(
                icon: ios ? CupertinoIcons.clock : Icons.schedule,
                color: context.semantic.info,
                title: title(item.taskKey),
                label: PlanCopy.unscheduledLabel(item),
                detail: PlanCopy.unscheduledDetail(item),
              ),
          ],
        ),
      if (view.conflicts.isNotEmpty)
        _RowGroup(
          header: PlanCopy.conflictsHeader,
          children: [
            for (final w in view.conflicts) _conflict(w, c, attention),
          ],
        ),
    ];
  }

  Widget _conflict(sched.PlanWarning warning, _Ctx c, Color color) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    final key = switch (warning) {
      sched.PinnedConflict(:final sessionKey) => sessionKey,
      sched.SessionAfterDeadline(:final sessionKey) => sessionKey,
      sched.TaskAlreadyComplete(:final sessionKey) => sessionKey,
      _ => '',
    };
    final session = c.sessions[key];
    final allows = session == null
        ? const SessionAllows()
        : SessionAllows.of(
            session,
            ref.read(clockProvider).now().millisecondsSinceEpoch,
          );
    final unpin = warning is sched.PinnedConflict && allows.pin;
    final begun = session?.isParked ?? false;
    final item = session == null ? null : c.tasks[session.taskId];
    final zone = ref.read(zoneConverterProvider);
    final icon = switch (warning) {
      sched.PinnedConflict(:final kind) =>
        kind == sched.PinnedConflictKind.afterDeadline
            ? (ios ? CupertinoIcons.calendar_badge_minus : Icons.event_busy)
            : kind == sched.PinnedConflictKind.taskAlreadyComplete
            ? (ios ? CupertinoIcons.checkmark_circle : Icons.task_alt)
            : (ios ? CupertinoIcons.pin : Icons.push_pin),
      sched.SessionAfterDeadline() =>
        ios ? CupertinoIcons.calendar_badge_minus : Icons.event_busy,
      _ => ios ? CupertinoIcons.checkmark_circle : Icons.task_alt,
    };
    return _WarningRow(
      icon: icon,
      color: color,
      title: item?.task.title ?? PlanCopy.unknownTask,
      label:
          (session != null &&
                  warning is sched.PinnedConflict &&
                  warning.kind == sched.PinnedConflictKind.overlapsBusyTime
              ? _parkedOverlap(session, c)
              : null) ??
          PlanCopy.conflictLabel(warning),
      detail: session == null ? null : _sessionWhen(session, zone),
      actionLabel: unpin
          ? PlanCopy.unpin
          : begun
          ? SessionCopy.details
          : null,
      onAction: _unpinning.contains(key)
          ? null
          : unpin
          ? () => _unpin(key)
          : begun
          ? () => _openSession(key)
          : null,
      // A pinned session in conflict, or a session of a finished task, can be
      // removed (UX_FLOWS §6, DESIGN_SYSTEM §8).
      removeAction:
          session != null &&
              allows.remove &&
              (warning is sched.PinnedConflict ||
                  warning is sched.TaskAlreadyComplete)
          ? (
              label: SessionCopy.removeSession,
              onTap: _unpinning.contains(key)
                  ? null
                  : () => _remove(
                      session,
                      item?.task.title ?? PlanCopy.unknownTask,
                      _sessionWhen(session, zone),
                    ),
            )
          : null,
    );
  }

  /// What to say when [session] shares its time with a session that was set
  /// aside (or is one itself); null when a busy time is in the way or no set
  /// aside session is involved.
  String? _parkedOverlap(StudySession session, _Ctx c) {
    final busyTimes = c.busyTimes;
    if (busyTimes == null) return null;
    final check = checkPlacement(
      session: session,
      startUtcMs: session.plannedStart.millisecondsSinceEpoch,
      endUtcMs: session.plannedEnd.millisecondsSinceEpoch,
      others: c.sessions.values.where((o) => session.isParked || o.isParked),
      windows: const [],
      busyTimes: busyTimes,
      dailyLimitMinutes: 0,
      zone: ref.read(zoneConverterProvider),
      // Only the overlap is read here, which the time does not change.
      nowUtcMs: 0,
    );
    final other = check.overlapping;
    if (check.insideBusyTime || other == null) return null;
    return other.isParked
        ? PlanCopy.parkedHolds(
            c.tasks[other.taskId]?.task.title ?? PlanCopy.unknownTask,
          )
        : PlanCopy.parkedOverlaps;
  }

  /// The planned slot, never [sessionSpan]: the engine judges conflicts on it
  /// (SCHEDULING_ALGORITHM §5), also for a parked session, so a begun one says
  /// "Planned for" to keep it apart from when it began.
  String _sessionWhen(StudySession s, ZoneConverter zone) {
    final start = zone.fromInstant(s.plannedStart.millisecondsSinceEpoch);
    final end = zone.fromInstant(s.plannedEnd.millisecondsSinceEpoch);
    final when =
        '${formatCivilDate(start.date)}, ${PlanCopy.range(start, end)}';
    return s.startedAt == null ? when : PlanCopy.plannedFor(when);
  }

  CivilDate? _latestOpenDeadline(Map<String, TaskListItem> tasks) {
    CivilDate? latest;
    for (final i in tasks.values) {
      if (i.task.isCompleted) continue;
      final d = i.task.deadline.date;
      if (latest == null || d.isAfter(latest)) latest = d;
    }
    return latest;
  }

  Widget _weekGroup(ReviewWeek week, _Ctx c) {
    // A single week starts open, so a plan is never accepted unseen; several
    // start collapsed. The student's own choice wins (see [weekToggles]).
    final toggles = ref.read(proposalReviewProvider.notifier).weekToggles;
    final open = toggles[week.start] ?? c.singleWeek;
    final header = PlanCopy.weekHeader(week, c.today, c.weekStartDay);
    void toggle() => setState(() => toggles[week.start] = !open);
    return _RowGroup(
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: header,
          onTap: toggle,
          excludeSemantics: true,
          child: _RowFrame(
            onTap: toggle,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    header,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const SizedBox(width: Space.sm),
                Icon(
                  isCupertinoPlatform(Theme.of(context).platform)
                      ? (open
                            ? CupertinoIcons.chevron_up
                            : CupertinoIcons.chevron_down)
                      : (open ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ),
          ),
        ),
        if (open)
          for (final item in week.items)
            _SessionRow(
              today: c.today,
              key: ValueKey('${item.kind.name}-${item.taskId}-${item.start}'),
              item: item,
              task: c.tasks[item.taskId],
              firstPlan: c.firstPlan,
            ),
      ],
    );
  }
}

/// What the rows need to look things up.
class _Ctx {
  const _Ctx({
    required this.tasks,
    required this.sessions,
    required this.busyTimes,
    required this.today,
    required this.weekStartDay,
    required this.singleWeek,
    required this.firstPlan,
  });

  final Map<String, TaskListItem> tasks;
  final Map<String, StudySession> sessions;

  /// Null while loading: no conflict row is reworded until they are known.
  final List<BusyTime>? busyTimes;
  final CivilDate today;
  final int weekStartDay;
  final bool singleWeek;
  final bool firstPlan;
}

/// The most of the review's height the pinned actions may take (large text on
/// a short window); past it they scroll inside the bar.
const _barShare = 0.4;

/// The least height at which the actions are pinned: 40% of it still holds a
/// whole button at text 2.0.
const _pinnedRoom = 3 * Space.xxxl + Space.xxl;

/// Accept and Reject under the scrolling review, on the page gutter, above the
/// home indicator. A route's snackbar rests under the page area, so it covers
/// neither.
class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.maxHeight, required this.child});

  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: gutter,
              vertical: Space.sm,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A free-standing block on the page gutter with the gap above it.
class _Block extends StatelessWidget {
  const _Block({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      pageGutter(context),
      Space.lg,
      pageGutter(context),
      0,
    ),
    child: child,
  );
}

/// The proposal summary (DESIGN_SYSTEM §7: the one card besides Today's slot).
class _Summary extends StatelessWidget {
  const _Summary({required this.view, required this.firstPlan});

  final ProposalView view;
  final bool firstPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final changes = firstPlan ? null : PlanCopy.changes(view);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radii.block),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                PlanCopy.summary(view),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (changes != null) ...[
              const SizedBox(height: Space.xs),
              Text(changes, style: theme.textTheme.bodyMedium),
            ],
            if (view.hasNothing) ...[
              const SizedBox(height: Space.xs),
              Text(
                PlanCopy.nothingToScheduleMessage,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A group of rows: an inset grouped section on iOS, a heading over a divided
/// list on Android. Both sit on the page gutter.
class _RowGroup extends StatelessWidget {
  const _RowGroup({this.header, required this.children});

  final String? header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isCupertinoPlatform(theme.platform)) {
      return GroupedSection(header: header, children: children);
    }
    return _Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Semantics(
                header: true,
                child: Text(header!, style: theme.textTheme.titleSmall),
              ),
            ),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One row inside a [_RowGroup]: the iOS grouped row, or a padded, at least
/// 48 dp tall row on Android. [onTap] makes the whole row the target.
class _RowFrame extends StatelessWidget {
  const _RowFrame({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      return GroupedRow.content(onTap: onTap, child: child);
    }
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Align(alignment: AlignmentDirectional.centerStart, child: child),
      ),
    );
    return onTap == null ? body : InkWell(onTap: onTap, child: body);
  }
}

/// A "Doesn't fit", "Planned later" or "Conflicts" row: icon, the task, what is
/// wrong in words (the icon and the words, never the color alone), the detail
/// and at most one action.
class _WarningRow extends StatelessWidget {
  const _WarningRow({
    required this.icon,
    required this.color,
    this.title,
    required this.label,
    this.spokenLabel,
    this.detail,
    this.actionLabel,
    this.onAction,
    this.removeAction,
  });

  final IconData icon;
  final Color color;
  final String? title;
  final String label;

  /// [label] with its durations in words. Only for the app's own words: a
  /// conflict label can name a task.
  final String? spokenLabel;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// "Remove session" beside [actionLabel] on a conflict row.
  final ({String label, VoidCallback? onTap})? removeAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _RowFrame(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title!, style: theme.textTheme.bodyLarge),
                // Neutral words: tinted text reads as a link. The icon
                // carries the level.
                Text(
                  label,
                  semanticsLabel: spokenLabel,
                  style: theme.textTheme.bodyMedium,
                ),
                if (detail != null)
                  Text(
                    detail!,
                    semanticsLabel: spokenDurations(spokenText(detail!)),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (actionLabel != null || removeAction != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: Space.lg,
                      children: [
                        if (actionLabel != null)
                          AppButton.text(
                            label: actionLabel!,
                            onPressed: onAction,
                          ),
                        // It deletes: the danger color and a bin, apart from
                        // the harmless Unpin beside it.
                        if (removeAction != null)
                          AppButton.text(
                            label: removeAction!.label,
                            destructive: true,
                            icon: Icons.delete_outline,
                            iosIcon: CupertinoIcons.delete,
                            onPressed: removeAction!.onTap,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One session of an open week group: what changes (a word and an icon), the
/// task, when, and a "Why here?" button that reveals the engine's first two
/// reasons.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    super.key,
    required this.item,
    required this.task,
    required this.today,
    required this.firstPlan,
  });

  final CivilDate today;
  final ReviewItem item;
  final TaskListItem? task;

  /// On a first plan every session is new: "Added" on each row is noise.
  final bool firstPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final semantic = context.semantic;
    final title = task?.task.title ?? PlanCopy.unknownTask;
    final subject = task?.subject;
    final change = firstPlan && item.kind == ChangeKind.added
        ? null
        : PlanCopy.changeLabel(item);
    final muted = theme.colorScheme.onSurfaceVariant;
    final (changeIcon, changeColor) = switch (item.kind) {
      ChangeKind.added => (
        ios ? CupertinoIcons.add_circled : Icons.add_circle_outline,
        semantic.success,
      ),
      ChangeKind.moved when item.sameStart => (
        ios ? CupertinoIcons.timer : Icons.timelapse,
        semantic.info,
      ),
      ChangeKind.moved => (
        ios ? CupertinoIcons.arrow_right_arrow_left : Icons.swap_horiz,
        semantic.info,
      ),
      ChangeKind.removed => (
        ios ? CupertinoIcons.minus_circled : Icons.remove_circle_outline,
        muted,
      ),
      ChangeKind.unchanged => (null, muted),
    };
    final when = PlanCopy.when(item);
    return _RowFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (change != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(changeIcon, size: 18, color: changeColor),
                const SizedBox(width: Space.xs),
                Flexible(
                  child: Text(
                    change,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: changeColor,
                    ),
                  ),
                ),
              ],
            ),
          Text(
            title,
            style: theme.textTheme.bodyLarge?.copyWith(
              decoration: item.kind == ChangeKind.removed
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
          if (subject != null)
            SubjectLine(name: subject.name, colorIndex: subject.colorIndex),
          Text(
            when,
            semanticsLabel: spokenDurations(spokenText(when)),
            style: context.appText.numericSmall.copyWith(color: muted),
          ),
          if (PlanCopy.before(item) case final was?)
            Text(
              was,
              semanticsLabel: spokenDurations(spokenText(was)),
              style: context.appText.numericSmall.copyWith(color: muted),
            ),
          if (item.kind != ChangeKind.removed)
            WhyHere(
              reasons: switch (task) {
                final t? => dueFromToday(
                  item.reasons,
                  task: t.task,
                  today: today,
                ),
                null => item.reasons,
              },
              dueToday: task != null && !task!.task.isOverdueOn(today),
              subject: '$title, ${spokenDurations(spokenText(when))}',
            ),
        ],
      ),
    );
  }
}
