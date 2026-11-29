import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:path_provider/path_provider.dart';

/// Catálogo carregado, com o tempo que levou (download ou asset, mais a
/// leitura), mostrado em Sobre: é a medida de quanto o pacote pesa no
/// aparelho.
class CatalogLoad {
  const CatalogLoad({required this.catalog, required this.elapsed});

  final Catalog catalog;
  final Duration elapsed;
}

/// De onde vem o texto de um arquivo do catálogo: a rede ([downloadText]) ou
/// os assets do app ([embeddedText]).
typedef CatalogText = Future<String> Function();

/// Lê um asset do app como texto (o `rootBundle.loadString`, nos testes um
/// substituto).
typedef AssetText = Future<String> Function(String key);

/// Pasta dos assets do catálogo embarcado (#440). No git, só um `.gitkeep`:
/// o build do `.ipa` (no repositório `ishinydex`) copia para cá o
/// `catalog.json` e o arquivo dos golpes da versão em `catalog.version`.
const embeddedCatalogDir = 'assets/catalog';

/// O texto de [url], pela rede.
CatalogText downloadText(Dio dio, String url) => () async {
  final response = await dio.get<String>(
    url,
    options: Options(responseType: ResponseType.plain),
  );
  return response.data!;
};

/// O texto do arquivo [file] do catálogo embarcado.
CatalogText embeddedText(AssetText read, String file) =>
    () => read('$embeddedCatalogDir/$file');

/// O [AssetText] de verdade. `cache: false`: o `rootBundle` guardaria o
/// texto (até 5,6 MB, nos golpes) na memória para sempre, e cada arquivo é
/// lido uma vez só.
Future<String> bundleText(String key) =>
    rootBundle.loadString(key, cache: false);

/// Lê o `catalog.json` de [text].
Future<CatalogLoad> loadCatalog(
  CatalogText text, {
  required String spriteBase,
}) async {
  final watch = Stopwatch()..start();
  final json = jsonDecode(await text()) as Map<String, dynamic>;
  final catalog = Catalog.fromJson(json, spriteBase: spriteBase);
  return CatalogLoad(catalog: catalog, elapsed: watch.elapsed);
}

/// Apaga o `catalog.json` que a v2.27 guardava na pasta de suporte do app
/// nativo (#427). Com o catálogo embarcado, ele não é mais lido, e ficaria
/// ocupando 1,7 MB para sempre. Uma falha (já apagado, sem pasta) não importa.
Future<void> removeLegacyCatalogCache({
  Future<Directory> Function()? directory,
}) async {
  try {
    final dir = await (directory ?? getApplicationSupportDirectory)();
    for (final name in ['catalog.json', 'catalog.json.part']) {
      final file = File('${dir.path}/$name');
      if (file.existsSync()) await file.delete();
    }
  } on Exception {
    // Sem a pasta (ou fora do app nativo): nada a apagar.
  }
}
