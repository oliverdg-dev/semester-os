import 'package:drift/drift.dart' show Variable;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';

import '../fixtures/seed_semester.dart';

/// Runs a widget test once on Android (Material 3) and once on iOS
/// (Cupertino), the two platforms BD6 targets.
final bothPlatforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

bool get isIos => defaultTargetPlatform == TargetPlatform.iOS;

/// An in-memory database for a widget test: the seed semester when [seed] is
/// true, otherwise empty. The seed is loaded outside the fake-async zone.
Future<AppDatabase> testDatabase(
  WidgetTester tester, {
  bool seed = false,
}) async {
  final db = AppDatabase.memory();
  if (seed) {
    await tester.runAsync(() => SeedSemester.load(db));
  }
  return db;
}

/// Runs [body] with real asynchrony (database reads and writes the test makes
/// directly), then lets the widgets catch up.
Future<T> asyncDb<T>(WidgetTester tester, Future<T> Function() body) async {
  final result = await tester.runAsync(body);
  await tester.pumpAndSettle();
  return result as T;
}

/// One study time every day, 18:00 to 21:00, so Today has something to plan
/// with (without study times it says "When can you study?").
Future<void> addStudyTimes(WidgetTester tester, AppDatabase db) =>
    tester.runAsync(() async {
      for (var day = 1; day <= 7; day++) {
        await db.customStatement(
          'INSERT INTO availability (id, day_of_week, start_minute, '
          "end_minute, created_at, updated_at) VALUES ('w$day', $day, 1080, "
          '1260, 1, 1)',
        );
      }
    });

/// Removes the seed semester's sessions, leaving tasks with nothing planned.
Future<void> clearSessions(WidgetTester tester, AppDatabase db) =>
    tester.runAsync(() => db.customStatement('DELETE FROM study_sessions'));

/// Opens a top-level destination from the navigation bar or tab bar.
Future<void> goToTab(WidgetTester tester, String label) async {
  // Wider Android windows swap the bar for a rail or drawer (RESPONSIVE_DESIGN §3).
  final side = find.byType(NavigationRail).evaluate().isNotEmpty
      ? find.byType(NavigationRail)
      : find.byType(NavigationDrawer);
  final bar = side.evaluate().isNotEmpty
      ? side
      : isIos
      ? find.byType(CupertinoTabBar)
      : find.byType(NavigationBar);
  await tester.tap(find.descendant(of: bar, matching: find.text(label)));
  await tester.pumpAndSettle();
}

/// Taps the page's add action: the "+" in the iOS navigation bar, the FAB on
/// Android.
Future<void> tapAdd(WidgetTester tester, String label) async {
  if (isIos) {
    await tester.tap(find.bySemanticsLabel(label).first);
  } else {
    await tester.tap(find.byTooltip(label));
  }
  await tester.pumpAndSettle();
}

/// Opens quick add from the Tasks tab's add action.
Future<void> openQuickAdd(WidgetTester tester) async {
  // From 600 dp Android's one add-task button is the rail or drawer's.
  if (!isIos && find.byTooltip('Add task').evaluate().isEmpty) {
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    return;
  }
  await tapAdd(tester, 'Add task');
}

/// Opens the full new-task form: quick add, then "More options".
Future<void> openNewTaskForm(WidgetTester tester) async {
  await openQuickAdd(tester);
  await tester.ensureVisible(find.text('More options'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('More options'));
  await tester.pumpAndSettle();
}

/// Taps [label] in the open alert dialog (Cupertino alert or Material dialog).
Future<void> tapDialogButton(WidgetTester tester, String label) async {
  final dialog = isIos
      ? find.byType(CupertinoAlertDialog)
      : find.byType(AlertDialog);
  await tester.tap(find.descendant(of: dialog, matching: find.text(label)));
  await tester.pumpAndSettle();
}

/// Taps [label] in the open action sheet (iOS) or bottom sheet (Android).
Future<void> tapSheetAction(WidgetTester tester, String label) async {
  final sheet = isIos
      ? find.byType(CupertinoActionSheet)
      : find.byType(BottomSheet);
  await tester.tap(find.descendant(of: sheet, matching: find.text(label)));
  await tester.pumpAndSettle();
}

/// Opens the "more actions" menu of the row named [name] and picks [action].
Future<void> rowAction(
  WidgetTester tester, {
  required String name,
  required String action,
}) async {
  final more = find.byTooltip('More actions for $name');
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
  await tapSheetAction(tester, action);
}

/// Scrolls the page until [finder] is on screen.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// Lets the Undo snackbar's 10 seconds run out.
Future<void> letSnackBarExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pumpAndSettle();
}

/// Taps a segment of the Tasks | Subjects control by its label.
Future<void> tapSegment(WidgetTester tester, String label) async {
  final control = find.byWidgetPredicate(
    (w) => isIos ? w is CupertinoSlidingSegmentedControl : w is SegmentedButton,
  );
  await tester.tap(find.descendant(of: control, matching: find.text(label)));
  await tester.pumpAndSettle();
}

/// Confirms the open date picker (Android "OK", iOS "Done").
Future<void> confirmDatePicker(WidgetTester tester) async {
  await tester.tap(find.text(isIos ? 'Done' : 'OK'));
  await tester.pumpAndSettle();
}

/// Opens Settings from the current tab's header and then Settings > Planning
/// defaults.
Future<void> openPlanningDefaults(WidgetTester tester) async {
  if (isIos) {
    await tester.tap(find.bySemanticsLabel('Settings').first);
  } else {
    await tester.tap(find.byTooltip('Settings'));
  }
  await tester.pumpAndSettle();
  await tester.tap(find.text('Planning defaults'));
  await tester.pumpAndSettle();
}

/// Presses the system back button (Android back, predictive back) the way the
/// platform sends it to the app.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Taps the navigation bar's back chevron (iOS) or the app bar's back button
/// (Android).
Future<void> tapBackButton(WidgetTester tester) async {
  await tester.tap(
    find.byType(isIos ? CupertinoNavigationBarBackButton : BackButton),
  );
  await tester.pumpAndSettle();
}

/// Confirms the open time picker (Android "OK", iOS "Done").
Future<void> confirmTimePicker(WidgetTester tester) =>
    confirmDatePicker(tester);

/// Types [text] into the [index]th text field of the page.
Future<void> typeInto(WidgetTester tester, int index, String text) async {
  await tester.enterText(find.byType(EditableText).at(index), text);
  await tester.pump();
}

/// Taps Save in the navigation bar or app bar of a form.
Future<void> tapSave(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

/// Reads the first row of a query as a map (null when there is none).
Future<Map<String, Object?>?> rowOf(
  WidgetTester tester,
  AppDatabase db,
  String sql, [
  List<Object?> args = const [],
]) async {
  final rows = await tester.runAsync(
    () => db
        .customSelect(
          sql,
          variables: [for (final a in args) Variable<Object>(a)],
        )
        .get(),
  );
  return rows!.isEmpty ? null : rows.first.data;
}

/// The switch of the [SwitchRow] labelled [label] ("End of day", "Repeat
/// weekly"): a Material switch on Android, a Cupertino switch on iOS.
Finder switchOf(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(SwitchRow)),
  matching: find.byType(isIos ? CupertinoSwitch : Switch),
);

/// Scrolls to the switch labelled [label] and taps it.
Future<void> tapSwitch(WidgetTester tester, String label) async {
  await tester.ensureVisible(switchOf(label));
  await tester.pumpAndSettle();
  await tester.tap(switchOf(label));
  await tester.pumpAndSettle();
}

/// Whether the switch labelled [label] is on.
bool switchValue(WidgetTester tester, String label) {
  final finder = switchOf(label);
  return isIos
      ? tester.widget<CupertinoSwitch>(finder).value
      : tester.widget<Switch>(finder).value;
}

/// Fails when a paragraph under the page body is cut off: more lines than its
/// `maxLines`, or a one-line paragraph with an ellipsis that is narrower than
/// its text. Paragraphs of the navigation bars (their titles are clamped by
/// the platform) are skipped. Text that wraps is fine; text that is lost is
/// not.
void expectNoTruncation(
  WidgetTester tester, {
  String? reason,
  Set<String> ellipsized = const {},
}) {
  final cut = <String>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is CupertinoNavigationBar ||
        widget is CupertinoSliverNavigationBar ||
        widget is AppBar ||
        widget is SliverAppBar ||
        widget is NavigationBar ||
        widget is CupertinoTabBar) {
      return;
    }
    final render = element.renderObject;
    if (widget is RichText && render is RenderParagraph) {
      final clipped =
          render.overflow == TextOverflow.ellipsis &&
          !render.softWrap &&
          render.getMaxIntrinsicWidth(double.infinity) > render.size.width + 1;
      if ((render.didExceedMaxLines || clipped) &&
          !(render.overflow == TextOverflow.ellipsis &&
              ellipsized.contains(render.text.toPlainText()))) {
        cut.add(render.text.toPlainText());
      }
    }
    element.visitChildren(visit);
  }

  tester.binding.rootElement!.visitChildren(visit);
  expect(cut, isEmpty, reason: reason ?? 'text cut off');
}

/// The app's buttons of one kind, on either platform (on iOS they are not
/// Material widgets, so a test must not look for `FilledButton` there).
Finder appButtons(AppButtonKind kind) => find.byWidgetPredicate(
  (w) => w is AppButton && w.kind == kind,
  description: '${kind.name} AppButton',
);

/// The app button of [kind] that says [label].
Finder appButton(AppButtonKind kind, String label) =>
    find.ancestor(of: find.text(label), matching: appButtons(kind));
