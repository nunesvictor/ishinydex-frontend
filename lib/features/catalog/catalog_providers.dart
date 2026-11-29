import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:ishinydex/features/local/local_data_providers.dart';

/// Tempo limite das requisições da inicialização ([bootDio]).
const bootTimeout = Duration(seconds: 20);

/// O `Dio` da inicialização (`main.dart`). O catálogo é baixado antes do
/// primeiro quadro: sem tempo limite, uma requisição pendurada deixaria o
/// app parado no splash para sempre (#176). Estourando, o erro chega ao
/// `main`, que mostra a `BootFailureApp` com o "Tentar novamente".
Dio bootDio() =>
    Dio(BaseOptions(connectTimeout: bootTimeout, receiveTimeout: bootTimeout));

/// Catálogo carregado na inicialização (`main.dart`), quando há
/// `CATALOG_URL`; `null` sem ele.
final catalogLoadProvider = Provider<CatalogLoad?>((ref) => null);

/// Lê os assets do app; os testes trocam por um substituto.
final assetTextProvider = Provider<AssetText>((ref) => bundleText);

/// De onde vem o `catalog.json` neste build: dos assets, com
/// `EMBEDDED_CATALOG` (app nativo, #440); senão, do `CATALOG_URL`. `null`
/// sem nenhum dos dois.
CatalogText? catalogSource(Env env, Dio dio, AssetText assetText) {
  if (env.embeddedCatalog) return embeddedText(assetText, 'catalog.json');
  final url = env.catalogUrl;
  return url == null ? null : downloadText(dio, url);
}

/// Overrides da inicialização. No modo local, ver [localOverrides] (sem o
/// catálogo, falha: quem chama mostra o erro). No modo demonstração com
/// catálogo, carrega o catálogo e troca o seed fixo do `FakeBackend` pelo
/// catálogo real. Se o catálogo não carregar, segue com o seed fixo (e
/// avisa no console): a demonstração nunca fica sem abrir.
Future<List<Override>> catalogOverrides(
  Env env,
  Dio dio, {
  Duration latency = const Duration(milliseconds: 250),
  LocalDataStorage? storage,
  AssetText assetText = bundleText,
  Future<void> Function() removeLegacyCache = removeLegacyCatalogCache,
}) async {
  final text = catalogSource(env, dio, assetText);
  if (env.localData) {
    if (text == null) {
      throw StateError(
        'O modo local precisa do catálogo (CATALOG_URL ou EMBEDDED_CATALOG).',
      );
    }
    // Sem esperar: a limpeza não atrasa a abertura.
    if (env.embeddedCatalog) unawaited(removeLegacyCache());
    return await localOverrides(
      env,
      text,
      storage ?? const PrefsLocalDataStorage(),
    );
  }
  if (text == null) return const [];
  try {
    final load = await loadCatalog(text, spriteBase: env.spritesBaseUrl);
    return [
      catalogLoadProvider.overrideWithValue(load),
      fakeBackendProvider.overrideWithValue(
        FakeBackend.fromCatalog(load.catalog, latency: latency),
      ),
    ];
  } on Object catch (error) {
    debugPrint('Catálogo indisponível ($error); usando a demonstração fixa.');
    return const [];
  }
}

/// Modo local: o catálogo e os dados salvos no aparelho viram o backend
/// local, e cada uso dele agenda a gravação ([SaveScheduler]).
Future<List<Override>> localOverrides(
  Env env,
  CatalogText text,
  LocalDataStorage storage, {
  Duration saveDelay = const Duration(milliseconds: 500),
}) async {
  final load = await loadCatalog(text, spriteBase: env.spritesBaseUrl);
  final store = LocalStore(storage);
  final backend = FakeBackend.local(load.catalog, records: await store.load());
  final data = LocalData(
    store: store,
    backend: backend,
    catalogVersion: load.catalog.version,
  );
  backend.onAccess = SaveScheduler(delay: saveDelay, save: data.save).schedule;
  return [
    catalogLoadProvider.overrideWithValue(load),
    fakeBackendProvider.overrideWithValue(backend),
    localDataProvider.overrideWithValue(data),
  ];
}
