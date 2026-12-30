import 'package:flutter/material.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../core/widgets/app_button.dart';
import 'plan_copy.dart';

/// "Why here?" and the reasons it reveals, the same in the proposal review and
/// in session detail (UX_FLOWS §6).
class WhyHere extends StatefulWidget {
  const WhyHere({
    super.key,
    required this.reasons,
    required this.subject,
    this.dueToday = false,
  });

  final List<sched.SessionReason> reasons;

  /// What a screen reader hears after "Why here?": the session asked about.
  final String subject;

  /// See [PlanCopy.why].
  final bool dueToday;

  @override
  State<WhyHere> createState() => _WhyHereState();
}

class _WhyHereState extends State<WhyHere> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        button: true,
        expanded: _open,
        label: '${PlanCopy.whyHere} ${widget.subject}',
        onTap: _toggle,
        excludeSemantics: true,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppButton.text(label: PlanCopy.whyHere, onPressed: _toggle),
        ),
      ),
      if (_open) Text(PlanCopy.why(widget.reasons, dueToday: widget.dueToday)),
    ],
  );
}
