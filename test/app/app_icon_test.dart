import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';

const _icons = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
const _res = 'android/app/src/main/res';

/// Width, height and color type from a PNG header.
({int width, int height, int colorType}) _png(String path) {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  return (
    width: data.getUint32(16),
    height: data.getUint32(20),
    colorType: data.getUint8(25),
  );
}

String _hex(int argb) =>
    (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

void main() {
  test('every iOS icon has its listed size and no transparency', () {
    final contents = jsonDecode(
      File('$_icons/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final images = (contents['images'] as List).cast<Map<String, dynamic>>();
    expect(images, isNotEmpty);
    for (final image in images) {
      final name = image['filename'] as String;
      final points = double.parse((image['size'] as String).split('x').first);
      final scale = int.parse((image['scale'] as String).replaceAll('x', ''));
      final png = _png('$_icons/$name');
      final pixels = (points * scale).round();
      expect((png.width, png.height), (pixels, pixels), reason: name);
      // 2 is RGB. The App Store refuses an icon with an alpha channel.
      expect(png.colorType, 2, reason: name);
    }
  });

  test('the older Android icons have the size of their density', () {
    const sizes = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };
    for (final MapEntry(key: density, value: size) in sizes.entries) {
      final png = _png('$_res/mipmap-$density/ic_launcher.png');
      expect((png.width, png.height), (size, size), reason: density);
    }
  });

  test('Android and iOS draw the icon in the same colors', () {
    final script = File('tool/render_app_icon.swift').readAsStringSync();
    final shape = File('$_res/drawable/ic_launcher_foreground.xml')
        .readAsStringSync();
    final colors = File('$_res/values/colors.xml').readAsStringSync();
    final accent = _hex(AppPalette.light.accent.toARGB32());
    expect(colors, contains('"ic_launcher_background">#$accent<'));
    expect(script, contains('0x$accent'));
    for (final color in ['FFFFFF', '5EC4B6']) {
      expect(shape, contains('#$color'));
      expect(script, contains('0x$color'));
    }
  });

  test('both launch screens have the background of the app', () {
    final light = _hex(AppPalette.light.background.toARGB32());
    final dark = _hex(AppPalette.dark.background.toARGB32());
    for (final (folder, color) in [('values', light), ('values-night', dark)]) {
      expect(
        File('$_res/$folder/colors.xml').readAsStringSync(),
        contains('"launch_background">#$color<'),
      );
      expect(
        File('$_res/$folder/styles.xml').readAsStringSync(),
        contains('@color/launch_background'),
      );
    }

    final set = jsonDecode(
      File('ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    String hexOf(Object? entry) {
      final color = (entry! as Map<String, dynamic>)['color'] as Map;
      final parts = color['components'] as Map;
      return [
        for (final channel in ['red', 'green', 'blue'])
          (parts[channel] as String).substring(2),
      ].join();
    }

    final entries = set['colors'] as List;
    expect(entries.map(hexOf), [light, dark]);
    expect(
      File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync(),
      contains('name="LaunchBackground"'),
    );
  });
}
