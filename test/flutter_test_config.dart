import 'dart:async';
import 'dart:io';

import 'package:ishinydex/core/widgets/remote_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Roda antes de cada arquivo de teste (convenção do `flutter_test`).
///
/// As imagens da internet do app nativo (#425) ficam sem disco e sem rede
/// nos testes: o `path_provider` não tem implementação aqui, e o caminho de
/// verdade (canal da plataforma, arquivo, `HttpClient`) não termina dentro
/// do relógio falso dos testes de tela. Assim, toda imagem da rede falha na
/// hora e cai no fallback, como o `NetworkImage` já fazia (o `flutter_test`
/// responde 400 a todo pedido). Os testes do próprio cache montam o seu.
///
/// As preferências deste aparelho ficam na memória: o que grava sem esperar
/// (a última caçada usada, #494) não falha por falta do canal.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  SharedPreferences.setMockInitialValues({});
  RemoteImageCache.instance = RemoteImageCache(
    directory: () async => throw const FileSystemException('sem disco'),
    download: (url) async => throw HttpException('sem rede', uri: url),
  );
  await testMain();
}
