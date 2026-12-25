import 'package:drift/isolate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';

import '../../support/a11y_ui.dart';
import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';

/// The "Last error" row holds a type name far longer than a settings value
/// (Settings > About & diagnostics).

class _Generic<A, B> implements Exception {}

/// The longest names the app can log: its own failures, Drift's wrapper and a
/// generic one.
final _errors = <Object>[
  const DatabaseRuntimeCorruptFailure(),
  const BackupMilestoneLinkFailure(),
  const SessionOutsideStudyTimesFailure(),
  _Generic<DriftRemoteException, Map<String, List<int>>>(),
];

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final width in [320.0, 360.0, 400.0]) {
    for (final scale in [1.0, 1.3, 2.0, 3.0]) {
      testWidgets(
        'last error at $width dp, text scale $scale',
        (tester) async {
          final semantics = tester.ensureSemantics();
          setWindowSize(tester, width, 640);
          String? copied;
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'Clipboard.setData') {
                copied = (call.arguments as Map)['text'] as String;
              }
              return null;
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null),
          );
          for (final error in _errors) {
            final log = ErrorLog()
              ..record(const UnexpectedFailure())
              ..record(error);
            final last = '${log.last!.code} (${log.last!.type})';
            await tester.pumpWidget(
              ProviderScope(
                key: UniqueKey(),
                overrides: [errorLogProvider.overrideWithValue(log)],
                child: MaterialApp(
                  theme: buildTheme(Brightness.light),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: const AboutDiagnosticsScreen(),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: last);

            final scrollable = find.byType(Scrollable).last;
            await tester.scrollUntilVisible(
              find.text(last),
              100,
              scrollable: scrollable,
            );
            final text = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.text(last),
                matching: find.byType(RichText),
              ),
            );
            expect(text.didExceedMaxLines, isFalse, reason: last);
            expect(text.maxLines, isNull);
            expect(text.overflow, isNot(TextOverflow.ellipsis));
            // All of it is drawn: the box is as tall as its lines. A type
            // name is one long word, so it may break inside when narrow.
            expect(
              text.size.height + 0.5,
              greaterThanOrEqualTo(text.getMinIntrinsicHeight(text.size.width)),
              reason: last,
            );
            final rect = tester.getRect(find.text(last));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(width));
            final spoken = spokenNodes(tester).join('\n');
            expect(spoken, contains('Last error'));
            expect(spoken, contains(last));

            await tester.scrollUntilVisible(
              find.text('Copy diagnostics'),
              100,
              scrollable: scrollable,
            );
            await tester.pump();
            copied = null;
            await tester.tap(find.text('Copy diagnostics'));
            await tester.pump();
            expect(copied, AboutDiagnosticsScreen.diagnosticsText(log));
            expect(copied, contains('SEM-APP-001 UnexpectedFailure'));
            expect(copied, contains('${log.last!.code} ${log.last!.type}'));
            expect(tester.takeException(), isNull, reason: last);
          }
          semantics.dispose();
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.android,
          TargetPlatform.iOS,
        }),
      );
    }
  }

  testWidgets('the copy holds the newest 20 entries, newest first', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final log = ErrorLog();
    for (var i = 0; i < 25; i++) {
      log.record(
        StateError('x'),
        StackTrace.fromString('#0      f$i (package:semester_os/x.dart:1:1)'),
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [errorLogProvider.overrideWithValue(log)],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const AboutDiagnosticsScreen(),
        ),
      ),
    );
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pump();
    expect(copied, AboutDiagnosticsScreen.diagnosticsText(log));
    expect(copied, contains('Recent errors: 25'));
    expect(
      RegExp(r'f(\d+) ').allMatches(copied!).map((m) => int.parse(m[1]!)),
      [for (var i = 24; i >= 5; i--) i],
    );
  });

  testWidgets(
    'with no error it still reads "None" beside the title',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const AboutDiagnosticsScreen(),
          ),
        ),
      );
      expect(
        tester.getCenter(find.text('None')).dx,
        greaterThan(tester.getTopRight(find.text('Last error')).dx),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
