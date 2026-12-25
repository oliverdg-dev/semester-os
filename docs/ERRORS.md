# SemesterOS Error Catalogue

Every failure the app can show has a stable code `SEM-<AREA>-<NNN>`. A test parses this table and fails if a `Failure` class in `lib/core/errors/` has no row. Diagnostics record the code, exception type and stack frames only, never message text from foreign exceptions.

Status: initial catalogue from Phase 0 (2026-10-12). Codes are added as features land; codes are never reused.

| Code | Where | User message | Cause | Fix |
|---|---|---|---|---|
| SEM-DB-001 | open | "SemesterOS couldn't open your data safely." | `quick_check` failed, file is not a database, or a `-wal` or `-journal` file is left with no database file | Restore from a backup, or Start fresh (old files kept) |
| SEM-DB-002 | open | "This data was made by a newer version of SemesterOS." | `user_version` newer than the app | Update the app, or restore an older backup |
| SEM-DB-003 | any write | "Couldn't save. Nothing was changed." | SQLite write failed (disk full, a constraint such as a missing subject) and was rolled back; corruption is not mapped here but goes to SEM-DB-004 | Free space and retry; report with diagnostics if it repeats |
| SEM-DB-004 | runtime | "SemesterOS couldn't read your data safely." | SQLITE_CORRUPT or SQLITE_NOTADB surfaced after open (also through Drift's isolate and statement wrappers) | The app switches to the recovery screen |
| SEM-DB-005 | recovery | "Couldn't finish. Your files are still on this device." | moving the database files aside or copying the backup failed (permissions, disk full) | Retry; nothing was deleted, and moved files stay in the app folder |
| SEM-DB-006 | open (upgrade) | "Couldn't update your data. It is safe and unchanged." | the data is from an older version and either the backup before the upgrade could not be written or the upgrade failed and was rolled back; the old file is untouched | Try again (or reopen the app); free storage first when the screen says the device is full; Start fresh keeps the old files |
| SEM-DATA-001 | any save | "Some of what you entered isn't valid." | a repository refused a value: empty or too long text, a number out of range (forms show the same rules inline first); Undo of a deleted study time that would now overlap another says "That study time can't come back: it now overlaps another one." | Fix the marked fields; entered data is kept |
| SEM-DATA-002 | edit, delete, undo | "That item no longer exists." | the subject or task was deleted while it was being edited | Go back to the list |
| SEM-PLAN-001 | accept | "Your plan changed. Regenerate?" | `PlanChangedFailure`: a task, session, study time, busy time or scheduling setting changed since the proposal was generated (DataVersion differs); theme, notification and planning-default edits do not count | Regenerate the proposal |
| SEM-PLAN-002 | accept | "Your plan changed. Regenerate?" | `PlanTimePassedFailure`: the clock passed the first proposed start by more than the 5-minute grace (`SchedulerConfig.startRoundingMinutes`), or the start of a planned session inside the horizon that the plan was built around | Regenerate the proposal |
| SEM-PLAN-003 | generate | "Couldn't build a plan. Nothing was changed." | `PlanGenerationFailure`: building the scheduler input or running the engine threw (bug) | Retry; report with diagnostics |
| SEM-SESSION-001 | start | "You're already studying another task. Pause it or finish it first." | a live session exists. The session service answers a start with a structured switch prompt (which names the task: "You're already studying {task}"); this failure is the repository's refusal when a start still gets through | Switch (park the current session or finish it), or finish or skip it first |
| SEM-SESSION-002 | delete task or subject | "Finish or skip the current session first." | the task (or, deleting a subject with its tasks, one of its tasks) has a live session | Finish or skip, then delete |
| SEM-SESSION-003 | edit time | "That overlaps another session." | overlap with another live session (planned, running, paused, completed or skipped; a finished session blocks the time it really ran, a parked one its planned slot). The form names the session and the time, and says when it was set aside (UX_FLOWS §6) | Pick another time |
| SEM-SESSION-004 | edit time | "That's outside your study times." | not wholly inside the enabled study times of the day(s) it touches, or inside a busy time | Pick another time or change study times |
| SEM-SESSION-005 | any session action | "That session can't do that right now." | the session's state does not allow the action (complete or skip a finished session, resume a running one, edit the time of, unpin or remove a started one); a stale screen | Nothing to do; the screen reloads |
| SEM-BACKUP-001 | import | "This file is too large to be a SemesterOS backup." | file > 10 MB (checked before parsing) | Choose the right file |
| SEM-BACKUP-002 | import | "This file isn't a SemesterOS backup." | not JSON, not a JSON object, or no whole-number `schemaVersion` of 1 or more | Choose a backup made by SemesterOS |
| SEM-BACKUP-003 | import | "This backup file is damaged." | starts like a backup but cannot be read (broken or cut off, invalid UTF-8, nested too deep), or a list or row is missing or of the wrong kind | Use another backup |
| SEM-BACKUP-004 | import | "This backup is from a newer SemesterOS (format {n}). Update the app, then try again." | `schemaVersion` higher than supported | Update the app |
| SEM-BACKUP-005 | import | "This backup has a task linked to a missing subject." | dangling task → subject reference | Use another backup |
| SEM-BACKUP-006 | import | "This backup has a session linked to a missing task." | dangling session → task reference | Use another backup |
| SEM-BACKUP-007 | import | "This backup has a milestone linked to a missing task." | dangling milestone → task reference | Use another backup |
| SEM-BACKUP-008 | import | "This backup contains duplicate records." | duplicate ids | Use another backup |
| SEM-BACKUP-009 | import | "This backup has an invalid study time." | `endMinute ≤ startMinute`, or study times of one day that overlap or are more than six | Use another backup |
| SEM-BACKUP-010 | import | "This backup has overlapping study sessions." | not raised: the app itself writes overlapping sessions (ARCHITECTURE §11); the code stays reserved | none |
| SEM-BACKUP-011 | import | "This backup has more than one session in progress." | > 1 active/paused session | Use another backup |
| SEM-BACKUP-012 | import | "This backup has a field that's too long." | string length limit exceeded (ids: 64) | Use another backup |
| SEM-BACKUP-013 | import | "This backup has an unknown value." | a wrong type, a null or missing required value, an unknown choice, an impossible date, a number or date out of range, a session planned for more than 48 hours, an id of `new`, or half a surrogate pair | Use another backup |
| SEM-BACKUP-014 | import | "Couldn't restore. Your current data is unchanged." | write failed mid-import (rolled back) | Free space and retry |
| SEM-BACKUP-015 | import | "Couldn't open that file." | the open dialog failed, the file could not be copied or read, or what came back is not a file | Try again, or save the file to the device first |
| SEM-BACKUP-020 | export | "Backup couldn't be created." | serialized backup failed validation (bug), or the database could not be read | Report with diagnostics |
| SEM-BACKUP-021 | export | "Couldn't save the file." | save dialog or file write failed | Choose another location |
| SEM-NOTIF-001 | reminders | "Notifications are off. You can turn them on in system settings." | permission denied or taken away. A state, not a failure: no `Failure` class and nothing logged; Settings > Reminders shows it as a banner titled "Notifications are off" | Allow notifications in system settings |
| SEM-NOTIF-002 | reminders | "Some reminders couldn't be scheduled." | platform scheduling failure; shown in Settings > Reminders only, never as an interruption | Reopen the app; reminders are re-planned |
| SEM-APP-001 | any screen | "Something went wrong on this screen." | unexpected exception (caught by global handler) | Retry or Go to Today; report with diagnostics |
