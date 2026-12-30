import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/domain/statuses.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';

/// Planned, Active, Paused, Completed, Skipped or Missed (DESIGN_SYSTEM §11):
/// the one status word of a session at [nowUtcMs]. A parked session past its
/// end reads Paused, never Missed.
String sessionStatusLabel(StudySession s, int nowUtcMs) {
  if (isMissed(s, nowUtcMs)) return 'Missed';
  if (isParkedPastEnd(s, nowUtcMs)) return 'Paused';
  return switch (s.status) {
    SessionStatus.planned => 'Planned',
    SessionStatus.active => 'Active',
    SessionStatus.paused => 'Paused',
    SessionStatus.completed => 'Completed',
    SessionStatus.skipped => 'Skipped',
  };
}

/// The icon that goes with a [sessionStatusLabel] (status is never colour
/// alone).
IconData sessionStatusIcon({required bool ios, required String status}) =>
    switch (status) {
      'Active' => ios ? CupertinoIcons.play_circle : Icons.play_circle_outline,
      'Paused' =>
        ios ? CupertinoIcons.pause_circle : Icons.pause_circle_outline,
      'Completed' =>
        ios ? CupertinoIcons.checkmark_circle : Icons.check_circle_outline,
      'Skipped' => ios ? CupertinoIcons.forward_end : Icons.skip_next_outlined,
      'Missed' => ios ? CupertinoIcons.calendar_badge_minus : Icons.event_busy,
      _ => ios ? CupertinoIcons.clock : Icons.schedule,
    };
