import 'package:dio/dio.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';

/// De onde vêm os golpes: o arquivo `moves-AAAA.MM.DD.json`, ao lado do
/// catálogo (backend#134).
abstract interface class MovesSource {
  /// Vem pela rede: a tela mostra o "Baixando", com o progresso. Dos assets,
  /// vai direto ao "Preparando".
  bool get downloads;

  /// O texto do arquivo. [onProgress] recebe os bytes recebidos e o total
  /// (`null` quando não se sabe, como numa resposta comprimida).
  Future<String> fetch(void Function(int received, int? total) onProgress);
}

/// Os golpes pela rede, no PWA.
///
/// O nome leva a versão do catálogo, então o conteúdo nunca muda: o service
/// worker (`web/sw.js`) guarda o arquivo num cache próprio, que sobrevive às
/// versões do app, e só baixa de novo quando o catálogo muda.
class NetworkMovesSource implements MovesSource {
  const NetworkMovesSource(this._dio, this.url);

  final Dio _dio;
  final String url;

  @override
  bool get downloads => true;

  @override
  Future<String> fetch(void Function(int received, int? total) onProgress) =>
      _dio
          .get<String>(
            url,
            options: Options(responseType: ResponseType.plain),
            onReceiveProgress: (received, total) =>
                onProgress(received, total > 0 ? total : null),
          )
          .then((response) => response.data!);
}

/// Os golpes dos assets do app, no app nativo (#440).
class EmbeddedMovesSource implements MovesSource {
  const EmbeddedMovesSource(this._read, this.file);

  final AssetText _read;

  /// O nome do arquivo (o `movesFile` do catálogo).
  final String file;

  @override
  bool get downloads => false;

  @override
  Future<String> fetch(void Function(int received, int? total) onProgress) =>
      embeddedText(_read, file)();
}
