import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../../support/load_fonts.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// "18:00–19:00" is never split across lines on session detail. In its own
/// file: the real fonts would change the contrast readings of other tests.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final width in [320.0, 375.0, 402.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$width wide, text $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = todayHarness();
        final taskId = await seedEssay(tester, h);
        final session = await seed(
          tester,
          () => h.sessions.create(
            NewStudySession(
              taskId: taskId,
              plannedStart: h.instant('2026-10-13', 18),
              plannedEnd: h.instant('2026-10-13', 19),
            ),
          ),
        );
        await pumpToday(tester, h, settle: true, width: width);
        await pushRoute(
          tester,
          Routes.sessionDetail(Routes.today),
          params: {'id': session.id},
        );
        final when = find.descendant(
          of: find.byType(SessionDetailScreen),
          matching: find.textContaining('18:00', findRichText: true),
        );
        final paragraph = tester.renderObject<RenderParagraph>(when.first);
        final text = paragraph.text.toPlainText();
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: text.indexOf('18:00'),
            extentOffset: text.length,
          ),
        );
        expect({for (final b in boxes) b.top.round()}, hasLength(1));
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  }
}
