---
target: Phase 5 screens (Insights, weekly review, Today card)
total_score: 26
max_score: 40
na_heuristics: 
p0_count: 0
p1_count: 2
target_identity: "file:/Users/oliskiee/semester-os/.claude/worktrees/full-plan/lib/features/insights/presentation/insights_screen.dart"
target_fingerprint: "sha256:3bef5395b5d6d1bff68b59168d5db15724d01d007241c014791f3d30ce94b54c"
target_path: /Users/oliskiee/semester-os/.claude/worktrees/full-plan/lib/features/insights/presentation/insights_screen.dart
timestamp: 2026-12-23T15-31-28Z
slug: nsights-presentation-insights-screen-dart-66c745e9
---
# Critique: SemesterOS Phase 5, Insights and weekly review (2026-12-23)
Method: dual-agent (A: design review · B: detector and native technical audit). Evidence: 24 goldens (Android look only), source, docs. Device checks were separate.

Score 26/40. H1 3, H2 3, H3 3, H4 2, H5 3, H6 3, H7 2, H8 2, H9 3, H10 2. Technical audit 16/20: accessibility 3, performance 3, theming 4, conformance 3, adaptivity 3. Detector: 0 findings, web only, proves nothing on Flutter.

Specificity: partly authored. The estimate card, hollow and filled bars and plain sentences belong to this product; five equal sections with no lead finding do not.

## Priority issues
- P1 The capacity shortfall is last, in body text, with no direct remedy; the weekly review omits it.
- P1 The suggestion says tasks "usually take" the scaled default, which can be untrue (default 2 h, tasks estimated 4 h that took 5 h: it says 2 h 30 m). Wording needs the owner.
- P2 The deadline summary omits overdue work while weeks exist.
- P2 Overdue tasks lose their icon and wording in the review.
- P2 The estimates section states no finding.
- P2 No way forward after a week with nothing studied.
- P2 Durations are given to screen readers as "45 m".
- P2 The review builds every task row at once.
- P3 Wide layouts leave empty space; small "Not planned" part under 6 dp; iOS rows respond on part of the row only; capacity result not announced; answered notes stay Tab stops; "·" in a spoken label; suggestion question not a heading.

## Minor
Three names for unplanned work; legend order differs from the bars; "The tallest bar is" describes the drawing; review lines lack full stops; "Plan this week" does not say its dates; no iOS goldens.
