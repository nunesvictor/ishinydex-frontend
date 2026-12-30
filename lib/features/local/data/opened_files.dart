import 'dart:async';

import 'package:flutter/services.dart';

/// Um arquivo aberto com o iShinyDex por outro app.
typedef OpenedFile = ({String name, Uint8List bytes});

/// Os arquivos que o iOS entrega ao app pelo "Abrir com" (#499): tocar no
/// arquivo de dados no app Arquivos, num anexo ou no Dropbox e escolher o
/// iShinyDex.
abstract interface class OpenedFiles {
  /// Só o app do iPhone recebe arquivos; na web, nada a fazer.
  bool get available;

  /// Pega (e apaga lá) o arquivo que chegou; `null` se não chegou nenhum.
  Future<OpenedFile?> take();

  /// Avisa quando um arquivo chega com o app aberto.
  Stream<void> get changes;
}

/// Sem lado nativo (a web, os testes).
class NoOpenedFiles implements OpenedFiles {
  const NoOpenedFiles();

  @override
  bool get available => false;

  @override
  Future<OpenedFile?> take() async => null;

  @override
  Stream<void> get changes => const Stream.empty();
}

/// Pelo canal `ishinydex/files` (`FilesBridge.swift`). O arquivo fica com o
/// Swift até o Flutter pedir: com o app fechado, ele chega antes de o
/// Flutter estar pronto para mostrar a confirmação.
class ChannelOpenedFiles implements OpenedFiles {
  ChannelOpenedFiles([this._channel = const MethodChannel('ishinydex/files')]) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') _changes.add(null);
    });
  }

  final MethodChannel _channel;
  final _changes = StreamController<void>.broadcast();

  @override
  bool get available => true;

  @override
  Future<OpenedFile?> take() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('take');
    if (raw case {'name': final String name, 'bytes': final Uint8List bytes}) {
      return (name: name, bytes: bytes);
    }
    return null;
  }

  @override
  Stream<void> get changes => _changes.stream;
}

OpenedFiles openedFilesFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? ChannelOpenedFiles()
    : const NoOpenedFiles();
