import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';

/// Words of the seed that codes, types, frames or the diagnostics header may
/// hold on their own. Every entry weakens the check for that one word only:
/// the whole text it came from is still looked for.
const _legitimateWords = {'data'};

/// Seeds the semester, plus the text the seed has none of: a busy time note.
Future<void> seedWithAllUserText(AppDatabase db) async {
  await SeedSemester.load(db);
  await db.customStatement(
    'INSERT INTO availability_exceptions (id, date, start_minute, end_minute, '
    'note, created_at, updated_at) VALUES '
    "('note-1', '2026-10-20', 840, 930, 'Dentist appointment downtown', 0, 0)",
  );
  await db.customStatement(
    'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
    'estimated_minutes, created_at, updated_at) VALUES '
    "('accented', 'Révision générale à Zürich', 'exam', '2026-10-30', 600, "
    '60, 0, 0)',
  );
}

/// Everything a student typed, read from [db] (tombstones included): each
/// text whole, and each of its words of 4 or more letters.
/// [userTextIn] says how they are matched.
Future<Set<String>> userText(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT name AS t FROM subjects '
        'UNION SELECT course_code FROM subjects '
        'UNION SELECT title FROM tasks '
        'UNION SELECT description FROM tasks '
        'UNION SELECT title FROM milestones '
        'UNION SELECT note FROM availability_exceptions',
      )
      .get();
  final texts = {
    for (final r in rows) ?r.readNullable<String>('t')?.toLowerCase(),
  };
  return {
    ...texts,
    for (final text in texts)
      for (final word in text.split(RegExp(r'[^\p{L}]+', unicode: true)))
        if (word.length >= 4 && !_legitimateWords.contains(word)) word,
  };
}

/// The user text found in [haystack], ignoring case. From 6 characters on it
/// is found anywhere, so joined and suffixed words count (`ResearchSummary`,
/// `Midterms`); shorter ones only as whole words (`read` is in `thread`).
List<String> userTextIn(String haystack, Set<String> corpus) {
  final lower = haystack.toLowerCase();
  return [
    for (final text in corpus)
      if (text.length >= 6
          ? lower.contains(text)
          : RegExp(
              '(?<!\\p{L})${RegExp.escape(text)}(?!\\p{L})',
              unicode: true,
            ).hasMatch(lower))
        text,
  ];
}

/// Fails when any user text is in the copied diagnostics, in any field of any
/// entry, or on the About & diagnostics screen (its "Last error" tile).
Future<void> expectNoUserText(
  WidgetTester tester,
  ErrorLog log,
  Set<String> corpus,
) async {
  expect(corpus.length, greaterThan(40), reason: 'the corpus was not read');
  expect(log.entries, isNotEmpty, reason: 'nothing was logged');
  final everything = [
    AboutDiagnosticsScreen.diagnosticsText(log),
    for (final e in log.entries) ...[
      e.code,
      e.type,
      ...e.frames,
      e.at.toString(),
      e.format(),
    ],
  ].join('\n');
  expect(userTextIn(everything, corpus), isEmpty, reason: everything);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [errorLogProvider.overrideWithValue(log)],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const AboutDiagnosticsScreen(),
      ),
    ),
  );
  await tester.pump();
  final last = log.last!;
  expect(find.text('${last.code} (${last.type})'), findsOneWidget);
  final screen = [
    for (final w in tester.widgetList<RichText>(find.byType(RichText)))
      w.text.toPlainText(),
  ].join('\n');
  // The screen's own words ("Your data") are not the student's.
  expect(userTextIn(screen, corpus), isEmpty, reason: screen);
  await tester.pumpWidget(const SizedBox());
}
