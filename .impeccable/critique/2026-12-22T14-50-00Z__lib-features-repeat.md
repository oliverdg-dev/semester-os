# Repeat critique: SemesterOS Phase 4 screens (2026-12-22)

Method: one read-only reviewer, 28 Android goldens plus code at `41a5090`. iOS, motion and spoken output were inferred from code.

Score 27/40 (previous 23/40): H1 3, H2 3, H3 2, H4 3, H5 3, H6 3, H7 2, H8 3, H9 3, H10 2. Native audit 15/20: accessibility 3, performance 3 (unmeasured), theming 4, adaptive 3, platform 2.

P1
1. "You can change this later" is false: session length, break, daily limit and theme have no Settings row.
2. The attention banner is forgotten on restart.
3. Phones and large text never show unplanned work after Accept.

P2
4. Over the daily limit is shown by colour only; grid headers show no load.
5. Grid blocks hide the subject name and the pin; accent stripe reads as a template.
6. Accept sits below every session in the review.
7. The timer content is off the page margin and shifts between active and paused.
8. "Why here?" is gone after Accept (needs a schema change).
9. iOS uses Material buttons outside onboarding.

P3
10. Some text buttons sit 12 dp right of their text on Android.
11. "More" on the timer and detail holds only Skip.
12. The stale-plan banner is not announced.
13. Onboarding does not say how many steps remain.
14. Beside an open review, Plan still says "No plan yet" with a second filled button.
