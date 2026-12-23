import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/app_button.dart';

import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Side insets (a cutout, landscape 3-button navigation): the pages and the
/// session bar stay clear of them once, not twice, beside the rail or drawer
/// and above a bottom navigation.
void main() {
  for (final (platform, width) in [
    (TargetPlatform.android, 400.0),
    (TargetPlatform.android, 700.0),
    (TargetPlatform.android, 1024.0),
    (TargetPlatform.iOS, 400.0),
    (TargetPlatform.iOS, 1024.0),
  ]) {
    testWidgets('${platform.name} $width: left and right 48', (tester) async {
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h, width: width, height: 600);
      await goToTab(tester, 'Plan');

      final beside = platform == TargetPlatform.android && width >= 600;
      final button = inBar(appButtons(AppButtonKind.text));
      final gutter = beside ? Space.xl : Space.gutterCompact;

      /// Left edge of the pane the page and the bar share, the page's title,
      /// the bar's icon and button, at these insets.
      Future<(double, double, double, double)> at(
        double left,
        double right,
      ) async {
        final ratio = tester.view.devicePixelRatio;
        final inset = FakeViewPadding(left: left * ratio, right: right * ratio);
        tester.view.padding = inset;
        tester.view.viewPadding = inset;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        return (
          tester.getRect(miniBar).left,
          tester.getRect(find.text('Update plan').hitTestable()).left,
          tester.getRect(inBar(find.byType(Icon)).first).left,
          tester.getRect(button).right,
        );
      }

      final (pane0, page0, icon0, button0) = await at(0, 0);
      expect(button0, lessThanOrEqualTo(width));

      // Left: beside the rail the navigation takes it, so what is in the pane
      // moves with the pane and no further.
      final (pane1, page1, icon1, _) = await at(48, 0);
      final shift = beside ? pane1 - pane0 : 48.0;
      if (beside) expect(shift, closeTo(48, 0.5));
      expect(page1 - page0, closeTo(shift, 0.5), reason: 'page');
      expect(icon1 - icon0, closeTo(shift, 0.5), reason: 'bar');
      expect(page1 - pane1, greaterThanOrEqualTo(gutter - 0.5));

      // Right: nothing else is there, so the bar keeps clear itself.
      final (_, _, _, button2) = await at(0, 48);
      expect(button2, closeTo(button0 - 48, 0.5));
      expect(tester.getRect(miniBar).right, width, reason: 'surface to edge');
    }, variant: TargetPlatformVariant.only(platform));
  }
}
