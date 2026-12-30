import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/undo_token.dart';

void main() {
  group('UndoToken', () {
    test('undo runs the restore once and reports true', () async {
      var runs = 0;
      final token = UndoToken('Task deleted', () async => runs++);
      expect(token.isActive, isTrue);
      expect(await token.undo(), isTrue);
      expect(runs, 1);
      expect(token.isActive, isFalse);
    });

    test('a second undo does nothing and reports false', () async {
      var runs = 0;
      final token = UndoToken('x', () async => runs++);
      await token.undo();
      expect(await token.undo(), isFalse);
      expect(runs, 1);
    });

    test('two undos started together restore once', () async {
      var runs = 0;
      final gate = Completer<void>();
      final token = UndoToken('x', () async {
        runs++;
        await gate.future;
      });
      final first = token.undo();
      final second = token.undo();
      gate.complete();
      expect([await first, await second], [true, false]);
      expect(runs, 1);
    });

    test('an expired token restores nothing', () async {
      var runs = 0;
      final token = UndoToken('x', () async => runs++)..expire();
      expect(token.isActive, isFalse);
      expect(await token.undo(), isFalse);
      expect(runs, 0);
    });

    test('expiring after use is harmless and does not notify', () async {
      var notified = 0;
      final token = UndoToken('x', () async {})..onExpire(() => notified++);
      await token.undo();
      token.expire();
      expect(notified, 0);
    });

    test('expire notifies listeners once; late listeners fire at once', () {
      var notified = 0;
      final token = UndoToken('x', () async {})..onExpire(() => notified++);
      token
        ..expire()
        ..expire();
      expect(notified, 1);
      token.onExpire(() => notified++);
      expect(notified, 2);
    });

    test('a failed restore leaves the token usable for a retry', () async {
      var attempts = 0;
      final token = UndoToken('x', () async {
        attempts++;
        if (attempts == 1) throw StateError('disk full');
      });
      await expectLater(token.undo(), throwsStateError);
      expect(token.isActive, isTrue);
      expect(await token.undo(), isTrue);
      expect(attempts, 2);
    });
  });

  group('UndoRegistry', () {
    test('registering a new token expires the previous one', () async {
      final registry = UndoRegistry();
      final first = UndoToken('a', () async {});
      final second = UndoToken('b', () async {});
      registry
        ..register(first)
        ..register(second);
      expect(first.isActive, isFalse);
      expect(second.isActive, isTrue);
      expect(registry.current, same(second));
    });

    test('expireAll (navigation) expires the current token', () async {
      final registry = UndoRegistry();
      final token = UndoToken('a', () async {});
      registry
        ..register(token)
        ..expireAll();
      expect(token.isActive, isFalse);
      expect(registry.current, isNull);
      expect(await token.undo(), isFalse);
    });

    test('expireAll with nothing registered is a no-op', () {
      UndoRegistry().expireAll();
    });
  });
}
