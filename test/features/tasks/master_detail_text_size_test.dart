import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/features/subjects/presentation/widgets/subject_tile.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/widgets/task_tile.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Text size changes under a list that is scrolled (RESPONSIVE_DESIGN §3). The
/// rows above the first one built change height, so the list corrects its
/// scroll offset while it lays out.
typedef _Steps = List<(double, double)>;

const _textOnly = <(double, double)>[(850, 3), (850, 1), (850, 3), (850, 1)];
const _withWidth = <(double, double)>[
  (390, 3),
  (850, 1),
  (1100, 3),
  (700, 1),
  (850, 3),
  (850, 1),
];

Future<AppDatabase> _manyRows(WidgetTester tester, {int copies = 0}) async {
  final db = await testDatabase(tester, seed: true);
  await asyncDb(tester, () async {
    final tasks = await db.select(db.tasks).get();
    final subjects = await db.select(db.subjects).get();
    await db.transaction(() async {
      for (var n = 0; n < copies; n++) {
        for (final r in tasks) {
          await db.into(db.tasks).insert(r.copyWith(id: '${r.id}-$n'));
        }
        for (final r in subjects) {
          await db
              .into(db.subjects)
              .insert(r.copyWith(id: '${r.id}-$n', name: '${r.name} $n'));
        }
      }
    });
  });
  return db;
}

Future<void> _start(WidgetTester tester, {int copies = 0}) async {
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final db = await _manyRows(tester, copies: copies);
  await pumpApp(tester, width: 850, height: 900, database: db);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await goToTab(tester, 'Tasks');
}

Finder _rows(Type tile, {bool offstage = false}) =>
    find.byType(tile, skipOffstage: !offstage);

ScrollPosition _list(WidgetTester tester, Type tile) =>
    Scrollable.of(tester.element(_rows(tile, offstage: true).first)).position;

/// Where each row on screen is.
Map<Key?, Rect> _layout(WidgetTester tester, Type tile) => {
  for (final element in _rows(tile).evaluate())
    ValueKey(switch (element.widget) {
      final TaskTile t => t.item.task.id,
      final SubjectTile s => s.summary.subject.id,
      _ => '',
    }): (element.renderObject! as RenderBox).localToGlobal(Offset.zero) &
        (element.renderObject! as RenderBox).size,
};

/// No layout was left unfinished.
void _expectSound(WidgetTester tester, String reason) {
  expect(tester.takeException(), isNull, reason: reason);
  // A list left half laid out is hidden, which a finder skips by default.
  for (final element
      in find.byType(SliverList, skipOffstage: false).evaluate()) {
    final sliver = element.renderObject! as RenderSliver;
    expect(sliver.geometry!.scrollOffsetCorrection, isNull, reason: reason);
  }
}

Future<void> _set(WidgetTester tester, double width, double scale) {
  tester.view.physicalSize = Size(width, 900);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  return tester.pumpAndSettle();
}

typedef _Case = ({
  Type tile,
  bool scrolled,
  bool form,
  bool quickAdd,
  bool background,
});

const _Case _base = (
  tile: TaskTile,
  scrolled: true,
  form: true,
  quickAdd: false,
  background: false,
);

Future<void> _run(WidgetTester tester, _Case c, _Steps steps) async {
  final tile = c.tile;
  // The seeded tasks already overflow the pane; the subjects need copies.
  await _start(tester, copies: tile == SubjectTile ? 3 : 0);
  if (tile == SubjectTile) await tapSegment(tester, 'Subjects');
  if (c.form) {
    final row = tile == TaskTile
        ? find.text('Memory quiz').first
        : _rows(SubjectTile).first;
    // Brought to the top first, as a student scrolled to it would have it.
    if (c.scrolled) {
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
    }
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Unsaved');
    await tester.pumpAndSettle();
  }
  if (c.scrolled) {
    await tester.drag(
      find.byKey(const ValueKey('list pane')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
  }
  final offset = _list(tester, tile).pixels;
  expect(offset, c.scrolled ? greaterThan(100) : 0);
  final before = _layout(tester, tile);
  expect(before, isNotEmpty);

  if (c.quickAdd) {
    unawaited(showQuickAdd(tester.element(_rows(tile).first)));
    await tester.pumpAndSettle();
  }
  if (c.background) await goToTab(tester, 'Today');
  for (final (width, scale) in steps) {
    await _set(tester, width, scale);
    _expectSound(tester, '$width $scale');
    // With one pane the form covers the list.
    final listShows =
        !c.form ||
        find.byKey(const ValueKey('list pane')).evaluate().isNotEmpty;
    if (listShows && !c.background) {
      expect(_rows(tile), findsWidgets, reason: '$width $scale');
    }
  }
  if (c.quickAdd) await systemBack(tester);
  if (c.background) await goToTab(tester, 'Tasks');
  await tester.pumpAndSettle();

  _expectSound(tester, 'end');
  // Short lists come back exactly. Far down the task list a lazy list keeps its
  // offset only roughly, since rows it has not built changed height; it must
  // not fall back to the top.
  if (!c.scrolled || !c.form || tile == SubjectTile) {
    expect(_list(tester, tile).pixels, offset);
    expect(_layout(tester, tile), before);
  } else {
    expect(_list(tester, tile).pixels, greaterThan(offset / 2));
    expect(_layout(tester, tile), isNotEmpty);
  }
  if (c.form) {
    expect(find.text('Unsaved'), findsOneWidget);
    if (tile == TaskTile) expect(find.byType(TaskFormScreen), findsOneWidget);
  }
}

void main() {
  final cases = <String, _Case>{
    'scrolled, form open': _base,
    'not scrolled, form open': (
      tile: TaskTile,
      scrolled: false,
      form: true,
      quickAdd: false,
      background: false,
    ),
    'scrolled, nothing open': (
      tile: TaskTile,
      scrolled: true,
      form: false,
      quickAdd: false,
      background: false,
    ),
    'Subjects scrolled, form open': (
      tile: SubjectTile,
      scrolled: true,
      form: true,
      quickAdd: false,
      background: false,
    ),
    'scrolled, form open, quick add over them': (
      tile: TaskTile,
      scrolled: true,
      form: true,
      quickAdd: true,
      background: false,
    ),
    'scrolled, form open, Tasks in the background': (
      tile: TaskTile,
      scrolled: true,
      form: true,
      quickAdd: false,
      background: true,
    ),
  };
  for (final MapEntry(key: name, value: c) in cases.entries) {
    for (final (steps, what) in [
      (_textOnly, 'text size'),
      (_withWidth, 'width and text size at once'),
    ]) {
      testWidgets('$name: $what', (tester) async {
        await _run(tester, c, steps);
      }, variant: bothPlatforms);
    }
  }

  // A long list, scrolled, resized and rescaled in a fixed random order.
  for (final seed in [1, 2, 3, 4]) {
    testWidgets('long list, walk $seed', (tester) async {
      await _start(tester, copies: 8);
      final random = Random(seed);
      var (width, scale) = (850.0, 1.0);
      for (var i = 0; i < 60; i++) {
        if (random.nextInt(3) == 0) {
          final by = [2000.0, 700.0, 150.0, -300.0, -1500.0][random.nextInt(5)];
          final list = _list(tester, TaskTile);
          list.jumpTo((list.pixels + by).clamp(0, list.maxScrollExtent));
          await tester.pumpAndSettle();
        } else if (random.nextBool()) {
          scale = [1.0, 1.3, 2.0, 3.0][random.nextInt(4)];
          await _set(tester, width, scale);
        } else {
          width = [390.0, 700.0, 850.0, 1100.0][random.nextInt(4)];
          await _set(tester, width, scale);
        }
        _expectSound(tester, 'step $i: $width $scale');
        expect(_rows(TaskTile), findsWidgets, reason: 'step $i');
      }
    }, variant: bothPlatforms);
  }
}
