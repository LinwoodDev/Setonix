import 'dart:io';

import 'package:generate_leap/generate_leap.dart';

Future<void> main() => generate(Directory.current);

Future<void> generate(Directory root) async {
  final dir = Directory('${root.path}/app/pack');
  await zipReproducable(dir, '${root.path}/app/assets/pack.stnx');
  final file = File('${root.path}/app/assets/pack.stnx');
  // Flutter skips updated assets with the same timestamp. Keep reproducible
  // timestamps inside the archive, but mark the bundle itself as rebuilt.
  await file.setLastModified(DateTime.now());
  // Copy to server/packs
  final output = File('${root.path}/server/packs/core.stnx');
  await output.parent.create(recursive: true);
  await output.writeAsBytes(await file.readAsBytes());
}
