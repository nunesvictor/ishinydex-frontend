import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';

import '../../fixtures/catalog_fixture.dart';

const _url = 'https://pages.example/ishinydex/catalog/catalog.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('loadCatalog', () {
    test('pela rede (PWA)', () async {
      final dio = Dio();
      DioAdapter(dio: dio)
          .onGet(_url, (server) => server.reply(200, catalogJson()));
      final load = await loadCatalog(
        downloadText(dio, _url),
        spriteBase: Env.defaultSpritesBaseUrl,
      );
      expect(load.catalog.version, 'catalog-2026.10.03');
      expect(load.elapsed, isA<Duration>());
    });

    test(
      'dos assets (app nativo, #440): o arquivo na pasta embarcada',
      () async {
        final keys = <String>[];
        final load = await loadCatalog(
          embeddedText((key) async {
            keys.add(key);
            return jsonEncode(catalogJson());
          }, 'catalog.json'),
          spriteBase: Env.defaultSpritesBaseUrl,
        );
        expect(load.catalog.version, 'catalog-2026.10.03');
        expect(keys, ['assets/catalog/catalog.json']);
      },
    );

    test('texto que não é catálogo: falha (a tela de erro)', () async {
      await expectLater(
        loadCatalog(
          () async => '<html>erro</html>',
          spriteBase: Env.defaultSpritesBaseUrl,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('bundleText lê um asset do app (o manifesto das fontes)', () async {
    expect(await bundleText('FontManifest.json'), isNotEmpty);
  });

  group('removeLegacyCatalogCache (#427)', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('catalog_cache'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('apaga o catálogo guardado e o meio gravado', () async {
      final saved = File('${dir.path}/catalog.json')..writeAsStringSync('{}');
      final partial = File('${dir.path}/catalog.json.part')
        ..writeAsStringSync('{');
      final other = File('${dir.path}/outro.json')..writeAsStringSync('{}');
      await removeLegacyCatalogCache(directory: () async => dir);
      expect(saved.existsSync(), false);
      expect(partial.existsSync(), false);
      expect(other.existsSync(), true);
      // Já apagado: nada acontece.
      await removeLegacyCatalogCache(directory: () async => dir);
    });

    test('sem a pasta: não quebra a abertura', () async {
      await removeLegacyCatalogCache(
        directory: () async => throw const FileSystemException('sem disco'),
      );
    });
  });
}
