import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:swamp_api/swamp_api.dart';

const _storage = FlutterSecureStorage();
final swampTokenStorage = SwampTokenStorage(
  read: _storage.read,
  write: _storage.write,
);
