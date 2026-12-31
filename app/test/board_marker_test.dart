import 'dart:ui';

import 'package:flame/components.dart' show Sprite, Vector2;
import 'package:flutter_test/flutter_test.dart';
import 'package:setonix/board/marker.dart';
import 'package:setonix/helpers/asset.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix_api/setonix_api.dart';

class _Assets extends GameAssetManager {
  _Assets() : super(fileSystem: SetonixFileSystem());

  final requests = <String>[];

  @override
  Future<Sprite?> loadSprite(
    String key,
    String namespace, {
    Vector2? srcPosition,
    Vector2? srcSize,
  }) async {
    requests.add('$namespace:$key');
    if (key == 'broken') throw const FormatException();
    final recorder = PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF123456), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(4, 4);
    picture.dispose();
    addTearDown(image.dispose);
    return Sprite(image);
  }
}

Future<List<int> Function(int, int)> _render(
  BoardMarkers markers,
  String key, {
  bool foreground = true,
  bool highContrast = false,
}) async {
  final recorder = PictureRecorder();
  markers.paint(
    Canvas(recorder),
    const Size.square(100),
    key,
    foreground: foreground,
    highContrast: highContrast,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(100, 100);
  picture.dispose();
  final data = await image.toByteData(format: ImageByteFormat.rawRgba);
  image.dispose();
  final pixels = data!.buffer.asUint8List();
  return (int x, int y) {
    final index = (100 * y + x) * 4;
    return pixels.sublist(index, index + 4);
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default styles distinguish moves, captures and check', () async {
    final markers = BoardMarkers();
    final move = await _render(markers, 'move');
    expect(move(50, 50).last, 255);
    expect(move(50, 5).last, 0);
    final capture = await _render(markers, 'capture');
    expect(capture(50, 50).last, 0);
    expect(capture(50, 5).last, 255);
    final check = await _render(markers, 'check', foreground: false);
    expect(check(50, 50).last, closeTo(107, 1));
    final corners = await _render(markers, 'check');
    expect(corners(4, 4).last, 255);
    expect(corners(50, 50).last, 0);
    final selection = await _render(markers, 'selection');
    expect(selection(50, 4).last, 255);
    final contrast = await _render(markers, 'selection', highContrast: true);
    expect(contrast(50, 1), [0, 0, 0, 255]);
  });

  test(
    'pack layers respect alignment, scale, color, opacity and plane',
    () async {
      final markers = BoardMarkers();
      await markers.configure(_Assets(), null, const {
        'move': [
          MarkerLayer(
            type: MarkerType.fill,
            alignment: 'topRight',
            scale: 0.25,
            foreground: true,
            color: '#ff0000',
            opacity: 0.5,
          ),
        ],
        'capture': [],
      });
      final top = await _render(markers, 'move');
      expect(top(80, 5).first, closeTo(128, 1));
      expect(top(80, 5).last, closeTo(128, 1));
      expect(top(74, 5).last, 0);
      expect(top(80, 25).last, 0);
      final bottom = await _render(markers, 'move', foreground: false);
      expect(bottom(80, 5).last, 0);
      final hidden = await _render(markers, 'capture');
      expect(hidden(50, 5).last, 0);
    },
  );

  test(
    'textures load once per mode and failures keep a visible hint',
    () async {
      final markers = BoardMarkers();
      final assets = _Assets();
      const icon = MarkerLayer(type: MarkerType.texture, texture: 'icon.png');
      await markers.configure(assets, ItemLocation('example', 'chess'), const {
        'move': [icon],
        'capture': [icon],
        'check': [MarkerLayer(type: MarkerType.texture, texture: 'broken')],
      });
      for (final key in ['move', 'capture']) {
        final pixel = await _render(markers, key);
        expect(pixel(50, 50), [0x12, 0x34, 0x56, 255]);
      }
      expect(assets.requests, ['example:icon.png', 'example:broken']);
      for (final key in ['check', 'unknown']) {
        final pixel = await _render(markers, key);
        expect(pixel(4, 4).last, 255);
      }
    },
  );
}
