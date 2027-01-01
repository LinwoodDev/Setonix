import 'dart:io';

import 'package:setonix_api/setonix_api.dart';

SetonixData coreModePack(String id) {
  String read(String file) => File('../app/pack/$file').readAsStringSync();
  final mode = GameModeMapper.fromJson(read('modes/$id.json'));
  var pack = SetonixData.empty();
  for (final name in [...mode.libraries, mode.script!]) {
    pack = pack.setScript(name, read('scripts/$name'));
  }
  return pack.setMode(id, mode);
}

String coreScript(String id) {
  final pack = coreModePack(id);
  final mode = pack.getMode(id)!;
  return pack.getScriptSource(mode.script!, libraries: mode.libraries)!;
}
