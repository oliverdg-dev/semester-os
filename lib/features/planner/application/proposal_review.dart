import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_log.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../domain/proposal.dart';
import 'plan_providers.dart';

/// What the review of a plan shows right now (UX_FLOWS §6). Held above any
/// screen, so a proposal stays open when the window changes between the
/// full-screen route (compact, medium) and the side panel (expanded).
final class ProposalReviewState {
  const ProposalReviewState({
    this.proposal,
    this.firstPlan = false,
    this.generationFailure,
    this.refusal,
    this.writeFailed = false,
  });

  /// The generated plan waiting for a decision; nothing in it is written.
  final Proposal? proposal;

  /// No plan exists yet (only "Study now" sessions, if any): "Not now"
  /// replaces "Reject".
  final bool firstPlan;

  /// The last generation failed (SEM-PLAN-003, or a database failure).
  final Failure? generationFailure;

  /// Accept was refused because the plan or the clock moved on (SEM-PLAN-001
  /// or SEM-PLAN-002): regenerate is the way forward.
  final Failure? refusal;

  /// Accept's write failed and rolled back. "Close" then only closes, so a
  /// plan that changes nothing can always be left.
  final bool writeFailed;

  bool get hasProposal => proposal != null;
}

/// Generates, shows, accepts and rejects plans. The logic is `PlanService`;
/// this only keeps what the screens share. Rejecting, leaving and "Not now"
/// drop the proposal and write nothing.
class ProposalReviewController extends Notifier<ProposalReviewState> {
  /// True while the full-screen review route is on screen. A plain field (not
  /// state): the Plan screen asks it before pushing the route again, and the
  /// route clears it when it goes, however it went.
  bool routeOpen = false;

  /// Week groups the student opened (true) or closed (false) by hand, by the
  /// first day of the week; a group not listed follows its default. Kept here,
  /// not in the screen, so the choice survives a resize between the route and
  /// the side panel. A new proposal, or leaving the review, clears it.
  final weekToggles = <CivilDate, bool>{};

  /// Bumped when the review is left, so a generation that was running then
  /// does not bring it back.
  int _epoch = 0;
  int _running = -1;

  /// The open review is "Plan this week": Regenerate keeps that horizon.
  bool _thisWeek = false;

  @override
  ProposalReviewState build() => const ProposalReviewState();

  /// Builds a plan and opens its review. [thisWeek] true plans today..today+6
  /// ("Plan this week", UX_FLOWS §8), false the default horizon; null (the
  /// Regenerate paths) keeps what the open review used. A second call
  /// while one is running does nothing, unless it asks for the other kind:
  /// then the running one is dropped and the asked one is built. The proposal already open (if any)
  /// stays until the new one arrives; a failure keeps it and is reported in
  /// [ProposalReviewState.generationFailure].
  Future<void> generate({bool? thisWeek}) async {
    final service = ref.read(planServiceProvider);
    // A second call during the same run does nothing; after the review was
    // left, a new run may start while the old one is still finishing.
    if (_running == _epoch) {
      if (thisWeek == null || thisWeek == _thisWeek) return;
      _epoch++;
    }
    final epoch = _running = _epoch;
    _thisWeek = thisWeek ?? _thisWeek;
    state = ProposalReviewState(
      proposal: state.proposal,
      firstPlan: state.firstPlan,
      refusal: state.refusal,
    );
    try {
      final now = ref.read(clockProvider).now().millisecondsSinceEpoch;
      final today = ref.read(zoneConverterProvider).fromInstant(now).date;
      final proposal = await service.generate(
        horizonStart: _thisWeek ? today : null,
        horizonEnd: _thisWeek ? today.addDays(6) : null,
      );
      final sessions = await ref.read(studySessionRepositoryProvider).listAll();
      if (!ref.mounted || epoch != _epoch) return;
      present(proposal, firstPlan: !sessions.any((s) => !s.isAdHoc));
    } on Object catch (error, stack) {
      if (!ref.mounted || epoch != _epoch) return;
      ref.read(errorLogProvider).record(error, stack);
      state = ProposalReviewState(
        proposal: state.proposal,
        firstPlan: state.firstPlan,
        generationFailure: error is Failure ? error : const UnexpectedFailure(),
      );
    } finally {
      if (_running == epoch) _running = -1;
    }
  }

  /// Opens the review of [proposal] (a fresh one clears every earlier notice).
  void present(Proposal proposal, {required bool firstPlan}) {
    weekToggles.clear();
    state = ProposalReviewState(proposal: proposal, firstPlan: firstPlan);
  }

  /// Reject, "Not now", Back: the proposal is dropped and nothing was written.
  void dismiss() {
    if (state.hasProposal || state.generationFailure != null) {
      _epoch++;
      _thisWeek = false;
      weekToggles.clear();
      state = const ProposalReviewState();
    }
  }

  /// Commits the open proposal. True when it was committed (the review is
  /// closed). False when nothing changed: a double tap, or a refusal, which
  /// is kept in [ProposalReviewState.refusal] with the proposal still open.
  /// Any other failure (the write failed and was rolled back) is rethrown for
  /// the screen to report; the proposal stays open and Accept works again.
  Future<bool> accept() async {
    final proposal = state.proposal;
    if (proposal == null) return false;
    try {
      final outcome = await ref.read(planServiceProvider).accept(proposal);
      if (outcome is! AcceptCommitted) return false;
      if (ref.mounted) {
        _thisWeek = false;
        weekToggles.clear();
        state = const ProposalReviewState();
      }
      return true;
    } on PlanChangedFailure catch (failure) {
      _refuse(failure);
      return false;
    } on PlanTimePassedFailure catch (failure) {
      _refuse(failure);
      return false;
    } on Object {
      if (ref.mounted) {
        state = ProposalReviewState(
          proposal: state.proposal,
          firstPlan: state.firstPlan,
          writeFailed: true,
        );
      }
      rethrow;
    }
  }

  void _refuse(Failure failure) {
    if (!ref.mounted) return;
    state = ProposalReviewState(
      proposal: state.proposal,
      firstPlan: state.firstPlan,
      refusal: failure,
    );
  }
}

final proposalReviewProvider =
    NotifierProvider<ProposalReviewController, ProposalReviewState>(
      ProposalReviewController.new,
    );
