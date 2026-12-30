import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A pasta do app, que o app Arquivos mostra em "No meu iPhone › iShinyDex"
/// (#499; o `UIFileSharingEnabled` do `Info.plist`). Só o app do iPhone tem;
/// na web, exportar continua baixando o arquivo.
class AppFolder {
  AppFolder({required this.available, Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationDocumentsDirectory;

  /// O app do iPhone ([web] falso e [platform] iOS).
  factory AppFolder.of({required bool web, required TargetPlatform platform}) =>
      AppFolder(available: !web && platform == TargetPlatform.iOS);

  final bool available;
  final Future<Directory> Function() _directory;

  /// Grava [bytes] como [name] na pasta (troca um arquivo de mesmo nome).
  Future<void> keep(String name, Uint8List bytes) async {
    final dir = await _directory();
    await File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
  }
}
