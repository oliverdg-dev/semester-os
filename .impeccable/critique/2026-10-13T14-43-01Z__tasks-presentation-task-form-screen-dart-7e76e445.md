---
target: Phase 2 screens (forms, settings, Today, Tasks)
total_score: 26
max_score: 40
na_heuristics: 
p0_count: 0
p1_count: 2
target_identity: "file:/Users/oliskiee/semester-os/.claude/worktrees/full-plan/lib/features/tasks/presentation/task_form_screen.dart"
target_fingerprint: "sha256:d1a0411308e76afa58876e5a0df42f11d26cd1f4f0436672ebfee115f0275ce9"
target_path: /Users/oliskiee/semester-os/.claude/worktrees/full-plan/lib/features/tasks/presentation/task_form_screen.dart
timestamp: 2026-10-13T14-43-01Z
slug: tasks-presentation-task-form-screen-dart-7e76e445
---
# Critique: SemesterOS Phase 2 screens (2026-10-13)
Method: dual-agent (design review + mechanical). Evidence: iPhone 15 simulator (7 captures), Pixel Fold emulator unfolded (3), goldens.

Score 26/40 (Phase 1: 18/28). H1 3, H2 2, H3 3, H4 2, H5 3, H6 3, H7 3, H8 2, H9 3, H10 2.

Improved: native iOS navigation, alert and segmented control; top-anchored Today; no dead controls; calm errors; dark mode holds.

## Priority issues
- [P1] iOS planning defaults: unit appended twice ("(%) (%)", "(minutes) (minutes)", Android too); CupertinoListTile maxLines 1 truncates labels at 2.0; CupertinoListSection.insetGrouped header 20 pt bold (+ toUpperCase) on all iOS settings sections; "Significant difference" jargon; input border uses outlineVariant (decorative, < 3:1). /impeccable clarify, polish
- [P1] iOS task form is outlined web boxes, 11 fields, deadline/estimate below fold; use grouped rows on iOS and order Title, Deadline, Subject, Type, Estimate, Priority, More details. /impeccable adapt, distill
- [P2] Quick add: type hidden in picker, estimate coupling invisible, Return with no date errors, date range 2000-2100, no Today/Tomorrow shortcuts, no Save and add another. /impeccable onboard, layout
- [P2] Today with tasks nearly blank; orphaned "Oct"; misleading "Nothing planned today". /impeccable layout
- [P2] Letter spacing inherited from M3 Roboto defaults on Plex (inferred). /impeccable typeset

## Mechanical
Detector: no Flutter signal. Hard-coded fontSize 17/14 (form_widgets, planning_defaults, task_tile, subject_tile), Radius 10, off-scale 6. No accessibility guideline tests (meetsGuideline) anywhere. iOS planning number field likely < 44 pt tall. iOS section headers lack header semantics.
