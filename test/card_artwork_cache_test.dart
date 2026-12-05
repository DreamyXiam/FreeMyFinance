import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:free_my_finance/card_artwork_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'selected artwork remains on disk for 30 days and then refreshes',
    () async {
      final directory = await Directory('build/test_card_artwork_cache')
          .create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      var now = DateTime.utc(2026, 1, 1);
      var downloads = 0;
      final client = MockClient((_) async {
        downloads++;
        return http.Response.bytes(
          [0x89, 0x50, 0x4e, 0x47, downloads],
          200,
          headers: {'content-type': 'image/png'},
        );
      });
      final cache = CardArtworkCache(
        directory: () async => directory,
        client: client,
        now: () => now,
      );
      final first = await cache.get('https://aircards.org/originals/card.png');
      expect(first, isNotNull);
      expect(await first!.exists(), isTrue);
      now = now.add(const Duration(days: 29));
      final reopened = CardArtworkCache(
        directory: () async => directory,
        client: client,
        now: () => now,
      );
      final same = await reopened.get(
        'https://aircards.org/originals/card.png',
      );
      expect(same!.path, first.path);
      expect(downloads, 1);

      now = now.add(const Duration(days: 1));
      final refreshed = await reopened.get(
        'https://aircards.org/originals/card.png',
      );
      expect(downloads, 2);
      expect(refreshed!.path, isNot(first.path));
      expect(await first.exists(), isFalse);
    },
  );

  test(
    'different URLs have separate files; failed downloads are not cached',
    () async {
      final directory = await Directory('build/test_card_artwork_isolation')
          .create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      final cache = CardArtworkCache(
        directory: () async => directory,
        client: MockClient((request) async {
          if (request.url.path.endsWith('bad.png')) {
            return http.Response('not found', 404);
          }
          return http.Response.bytes(
            [0x89, 0x50, 0x4e, 0x47],
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      final one = await cache.get('https://aircards.org/a.png');
      final two = await cache.get('https://aircards.org/b.png');
      expect(one!.path, isNot(two!.path));
      expect(await cache.get('https://aircards.org/bad.png'), isNull);
      expect(await cache.get('http://aircards.org/a.png'), isNull);
    },
  );

  test(
    'tolerates slight negative clock skew and concurrent expired cleanup',
    () async {
      final directory = await Directory('build/test_card_artwork_skew')
          .create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      var now = DateTime.utc(2026, 6, 1, 12, 0, 0);
      var downloads = 0;
      final cache = CardArtworkCache(
        directory: () async => directory,
        now: () => now,
        client: MockClient((_) async {
          downloads++;
          return http.Response.bytes(
            [0x89, 0x50, 0x4e, 0x47, downloads],
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      final stale = File('${directory.path}${Platform.pathSeparator}old-1.img');
      await stale.writeAsBytes([1, 2, 3, 4]);
      await stale.setLastModified(now.subtract(const Duration(days: 31)));

      final results = await Future.wait([
        cache.get('https://aircards.org/one.png'),
        cache.get('https://aircards.org/two.png'),
      ]);
      expect(results[0], isNotNull);
      expect(results[1], isNotNull);
      expect(await stale.exists(), isFalse);

      // Clock moves back by 10 seconds: cached file must not be discarded.
      now = now.subtract(const Duration(seconds: 10));
      final cachedAgain = await cache.get('https://aircards.org/one.png');
      expect(cachedAgain?.path, results[0]?.path);
      expect(downloads, 2);
    },
  );
}
