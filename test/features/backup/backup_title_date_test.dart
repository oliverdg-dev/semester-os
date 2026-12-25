import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/adaptive_dialogs.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';

import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The date in the restore question, measured with the app's own fonts: its
/// weekday, day and month stay together up to text 1.3, and no word of it is
/// ever cut.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  final today = CivilDate(2026, 10, 12);
  for (final (date, day, year) in [
    (CivilDate(2026, 10, 9), 'Fri 9 Oct', ''),
    (CivilDate(2026, 9, 30), 'Wed 30 Sep', ''),
    (CivilDate(2025, 9, 24), 'Wed 24 Sep', ' 2025'),
  ]) {
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 1.3, 1.31, 2.0, 3.0]) {
        testWidgets('$day$year at $width, text $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          setWindowSize(tester, width, 900);
          late String shown;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.light),
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    shown = BackupCopy.replaceDate(
                      date,
                      today: today,
                      scaler: MediaQuery.textScalerOf(context),
                    );
                    showReplaceDialog(
                      context,
                      title: BackupCopy.replaceTitle(shown),
                      message: 'm',
                      backUpLabel: BackupCopy.backUpFirst,
                      replaceLabel: BackupCopy.replace,
                    );
                  },
                  child: const Text('ask'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('ask'));
          await tester.pumpAndSettle();

          final small = scale <= 1.3;
          expect(shown, '${small ? day.replaceAll(' ', '\u00a0') : day}$year');
          final title = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.textContaining('Replace everything'),
              matching: find.byType(RichText),
            ),
          );
          final text = title.text.toPlainText().replaceAll('\u00a0', ' ');
          Set<int> lines(int start, int length) => {
            for (final box in title.getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + length),
            ))
              box.top.round(),
          };
          var at = text.indexOf(day);
          if (small) expect(lines(at, day.length), hasLength(1));
          for (final word in '$day$year'.split(' ')) {
            expect(lines(at, word.length), hasLength(1), reason: word);
            at += word.length + 1;
          }
          expect(tester.takeException(), isNull);
        }, variant: bothPlatforms);
      }
    }
  }
}
