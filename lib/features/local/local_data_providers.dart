import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/local/data/app_folder.dart';
import 'package:ishinydex/features/local/data/data_file_io.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:ishinydex/features/local/data/opened_files.dart';
import 'package:ishinydex/features/local/domain/data_merge.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shiny_locks/shiny_lock_providers.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';

/// Dados do modo local (exportar/importar); `null` fora dele.
final localDataProvider = Provider<LocalData?>((ref) => null);

final dataFileIoProvider = Provider<DataFileIo>(
  (ref) => FilePickerDataFileIo(),
);

/// A pasta do app no app Arquivos (#499).
final appFolderProvider = Provider<AppFolder>(
  (ref) => AppFolder.of(web: kIsWeb, platform: defaultTargetPlatform),
);

/// Os arquivos abertos com o app pelo "Abrir com" (#499).
final openedFilesProvider = Provider<OpenedFiles>(
  (ref) => openedFilesFor(web: kIsWeb, platform: defaultTargetPlatform),
);

/// O arquivo exportado; `kept`: gravado na pasta do app (#499), e não
/// baixado ou passado à folha de compartilhar.
typedef ExportedFile = ({String name, Uint8List bytes, bool kept});

/// Resumo de um arquivo de dados, mostrado antes de importar.
typedef DataFileSummary = ({
  int dexes,
  int specimens,
  int saves,
  DateTime savedAt,
});

/// O arquivo de dados do aparelho: exportar e importar (substituindo ou
/// juntando). O sync vai usar o mesmo caminho.
class LocalData {
  LocalData({
    required this.store,
    required this.backend,
    required this.catalogVersion,
  });

  final LocalStore store;
  final FakeBackend backend;
  final String catalogVersion;

  /// Chamado quando os dados do aparelho mudam e são gravados (edição ou
  /// importação); o sync usa para enviar as mudanças.
  void Function()? onChanged;

  /// Grava, se algo mudou desde a última gravação, e avisa [onChanged].
  Future<void> save() async {
    if (await store.save(backend.records, catalog: catalogVersion)) {
      onChanged?.call();
    }
  }

  /// O sync deste aparelho (#393): marca as datas e limpa as exclusões que
  /// todos já receberam, e grava.
  Future<void> markSynced(String device, DateTime at) async {
    store.markSynced(device, at);
    await store.save(backend.records, catalog: catalogVersion, force: true);
  }

  /// O arquivo atual, com as datas em dia.
  Map<String, dynamic> currentFile() =>
      store.file(backend.records, catalog: catalogVersion);

  /// Nome e conteúdo do arquivo para baixar: `ishinydex-AAAA-MM-DD.json`.
  ({String name, Uint8List bytes}) export({DateTime? today}) {
    final day = (today ?? DateTime.now()).toIso8601String().substring(0, 10);
    return (
      name: 'ishinydex-$day.json',
      bytes: utf8.encode(jsonEncode(currentFile())),
    );
  }

  /// Lê e valida um arquivo escolhido ([DataFailure] se não servir).
  static Map<String, dynamic> read(Uint8List bytes) {
    final String raw;
    try {
      raw = utf8.decode(bytes);
    } on FormatException {
      throw const DataFailure(Problem.notADataFile());
    }
    return LocalStore.parse(raw);
  }

  static DataFileSummary summarize(Map<String, dynamic> file) {
    final records = file['records'] as Map<String, dynamic>;
    int count(String type) => (records[type] as List?)?.length ?? 0;
    return (
      dexes: count('dexes'),
      specimens: count('specimens'),
      saves: count('saves'),
      savedAt: DateTime.parse(file['savedAt'] as String).toLocal(),
    );
  }

  /// Passa a usar [file] (ou a junção dele com os dados do aparelho, com
  /// [merge]) e grava. [notify]: avisar [onChanged] (o sync, que também
  /// importa, não precisa ser avisado do que ele mesmo fez).
  Future<void> import(
    Map<String, dynamic> file, {
    required bool merge,
    bool notify = true,
  }) async {
    final current = currentFile();
    final next = merge
        ? mergeDataFiles(current, file)
        : replaceDataFile(current, file);
    try {
      backend.replaceRecords(store.adopt(next));
    } on Object {
      // O backend voltou ao que era (#388); o store também, para a próxima
      // gravação não comparar os dados de antes com o arquivo que falhou.
      store.adopt(current);
      rethrow;
    }
    await store.save(backend.records, catalog: catalogVersion);
    if (notify) onChanged?.call();
  }
}

final localDataActionsProvider = Provider<LocalDataActions>(
  LocalDataActions.new,
);

/// Exportar e importar a partir da interface (Ajustes).
class LocalDataActions {
  LocalDataActions(this._ref);

  final Ref _ref;

  LocalData get _data => _ref.read(localDataProvider)!;

  /// No app do iPhone, grava o arquivo na pasta do app (#499); nos outros,
  /// baixa. Devolve o arquivo, para compartilhar depois.
  Future<ExportedFile> export() async {
    final file = _data.export();
    final folder = _ref.read(appFolderProvider);
    if (folder.available) {
      await folder.keep(file.name, file.bytes);
    } else {
      await _ref.read(dataFileIoProvider).save(file.name, file.bytes);
    }
    return (name: file.name, bytes: file.bytes, kept: folder.available);
  }

  /// Escolhe e valida um arquivo ([DataFailure] se não servir);
  /// `null` se a pessoa desistir.
  Future<({String name, Map<String, dynamic> file})?> pick() async {
    final picked = await _ref.read(dataFileIoProvider).pick();
    if (picked == null) return null;
    return (name: picked.name, file: LocalData.read(picked.bytes));
  }

  /// O arquivo aberto pelo "Abrir com" (#499), validado ([DataFailure] se
  /// não servir); `null` se não chegou nenhum.
  Future<({String name, Map<String, dynamic> file})?> takeOpened() async {
    final opened = await _ref.read(openedFilesProvider).take();
    if (opened == null) return null;
    return (name: opened.name, file: LocalData.read(opened.bytes));
  }

  /// Importa e recarrega tudo que a tela mostra ([notify]: ver
  /// [LocalData.import]).
  Future<void> import(
    Map<String, dynamic> file, {
    required bool merge,
    bool notify = true,
  }) async {
    await _data.import(file, merge: merge, notify: notify);
    _ref.read(slotActionsProvider).specimensChanged();
    _ref
      ..invalidate(trainersProvider)
      ..invalidate(savesProvider)
      ..invalidate(shinyHuntsProvider)
      ..invalidate(teamsProvider)
      ..invalidate(shinyLocksProvider)
      // A ficha da forma traz o shiny lock (`isShinylocked`).
      ..invalidate(formDetailProvider)
      ..invalidate(linkPreviewProvider)
      ..invalidate(formSlotsProvider)
      ..invalidate(slotSearchProvider)
      ..invalidate(availableSpecimensProvider)
      ..invalidate(dexPreviewProvider);
  }
}
