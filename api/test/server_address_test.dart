import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

void main() {
  group('server addresses', () {
    test('connects directly to the default game port when omitted', () {
      final parsed = parseServerAddress('  play.example.org/game?x=1  ', true);
      expect(
        parsed,
        Uri.parse('wss://play.example.org:$kDefaultPort/game?x=1'),
      );
      expect(
        buildServerAddress(parsed, false, webSockets: false),
        Uri.parse('http://play.example.org:$kDefaultPort/game?x=1'),
      );
    });

    test('preserves explicit ports when normalizing server addresses', () {
      for (final (address, secure, expected) in [
        ('http://play.example.org:80', false, 'ws://play.example.org:80'),
        ('HTTPS://play.example.org:443', true, 'wss://play.example.org:443'),
        ('play.example.org:443', true, 'wss://play.example.org:443'),
        ('//play.example.org:123', true, 'wss://play.example.org:123'),
        ('ws://play.example.org:123', true, 'wss://play.example.org:123'),
        ('[::1]:234/game?x=1', false, 'ws://[::1]:234/game?x=1'),
      ]) {
        expect(parseServerAddress(address, secure), Uri.parse(expected));
      }
    });

    test('uses the explicit HTTPS port for saved server status requests', () {
      final server = ListGameServer(address: 'https://play.example.org:443');
      expect(server.buildAddress().port, 443);
      expect(server.buildAddress(webSockets: false).port, 443);
    });

    test('parses host:port while preserving the path and query', () {
      final result = buildServerAddress(
        Uri.parse('localhost:28006/game?world=main'),
        false,
      );
      expect(result, Uri.parse('ws://localhost:28006/game?world=main'));
    });

    test('rejects missing hosts', () {
      for (final address in ['', '/', 'wss:///']) {
        expect(() => parseServerAddress(address, true), throwsFormatException);
        expect(
          () => buildServerAddress(Uri.parse(address), true),
          throwsFormatException,
        );
      }
      expect(() => parseServerAddress('  ', false), throwsFormatException);
    });
  });
}
