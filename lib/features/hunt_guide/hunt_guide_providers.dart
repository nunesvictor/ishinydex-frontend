import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/hunt_guide/domain/encounters_data.dart';
import 'package:ishinydex/features/moves/data/moves_source.dart';
import 'package:ishinydex/features/moves/moves_providers.dart';

/// De onde vêm os encontros (#476): o `encountersFile` do catálogo, como os
/// golpes (as mesmas fontes: dos assets no app nativo, ou baixado de ao
/// lado do `catalog.json`). `null` sem o arquivo: o guia mostra os métodos,
/// sem os lugares.
final encountersSourceProvider = Provider<MovesSource?>((ref) {
  final env = ref.watch(envProvider);
  final file = ref.watch(fakeBackendProvider).catalog?.encountersFile;
  if (file == null) return null;
  if (env.embeddedCatalog) {
    return EmbeddedMovesSource(ref.watch(assetTextProvider), file);
  }
  final catalogUrl = env.catalogUrl;
  if (catalogUrl == null) return null;
  return NetworkMovesSource(
    ref.watch(movesDioProvider),
    Uri.parse(catalogUrl).resolve(file).toString(),
  );
});

/// Os encontros, carregados na primeira vez que o guia abre e guardados
/// enquanto o app está aberto. `null` sem o arquivo.
final encountersProvider = FutureProvider<EncountersData?>((ref) async {
  final source = ref.watch(encountersSourceProvider);
  if (source == null) return null;
  final text = await source.fetch((_, _) {});
  return EncountersData.fromJson(jsonDecode(text) as Map<String, dynamic>);
});
