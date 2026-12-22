import 'package:flutter/material.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import 'plan_copy.dart';

/// "Why here?" and the reasons it reveals, the same in the proposal review and
/// in session detail (UX_FLOWS §6).
class WhyHere extends StatefulWidget {
  const WhyHere({super.key, required this.reasons, required this.subject});

  final List<sched.SessionReason> reasons;

  /// What a screen reader hears after "Why here?": the session asked about.
  final String subject;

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
          child: TextButton(
            // No side padding, so the text lines up with what is above it;
            // the minimum size keeps the 48 dp / 44 pt target.
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 48),
            ),
            onPressed: _toggle,
            child: const Text(PlanCopy.whyHere),
          ),
        ),
      ),
      if (_open) Text(PlanCopy.why(widget.reasons)),
    ],
  );
}
