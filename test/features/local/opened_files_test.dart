import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/web/share_outcome.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/local/data/app_folder.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:ishinydex/features/local/data/opened_files.dart';
import 'package:ishinydex/features/local/local_data_providers.dart';
import 'package:ishinydex/features/local/presentation/local_data_tiles.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';

import '../../helpers/helpers.dart';

/// O "Abrir com" dos testes: entrega o arquivo que o teste pôs.
class _FakeOpenedFiles implements OpenedFiles {
  OpenedFile? next;
  final _changes = StreamController<void>.broadcast();

  @override
  bool get available => true;

  @override
  Future<OpenedFile?> take() async {
    final taken = next;
    next = null;
    return taken;
  }

  /// Chegou um arquivo com o app aberto.
  void notify() => _changes.add(null);

  @override
  Stream<void> get changes => _changes.stream;
}

/// Um arquivo de dados de outro aparelho, com um treinador a mais.
OpenedFile _otherDeviceFile() {
  final other = FakeBackend.seeded()
    ..addTrainer(name: 'Gary', trainerId: '777777');
  final file = LocalData(
    store: LocalStore(InMemoryLocalDataStorage()),
    backend: other,
    catalogVersion: 'catalog-x',
  ).export();
  return (name: file.name, bytes: file.bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('o canal', () {
    const channel = MethodChannel('ishinydex/files');

    test('take: o arquivo, nada ou algo que não é arquivo', () async {
      final answers = <Object?>[
        {
          'name': 'a.json',
          'bytes': Uint8List.fromList([1, 2]),
        },
        null,
        {'name': 'a.json'},
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'take');
            return answers.removeAt(0);
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final files = ChannelOpenedFiles();
      expect(files.available, isTrue);
      final first = await files.take();
      expect(first?.name, 'a.json');
      expect(first?.bytes, [1, 2]);
      expect(await files.take(), isNull);
      expect(await files.take(), isNull);
    });

    test('o aviso de arquivo novo', () async {
      final files = ChannelOpenedFiles();
      final changed = files.changes.first;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'ishinydex/files',
            const StandardMethodCodec().encodeMethodCall(const MethodCall('x')),
            (_) {},
          );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'ishinydex/files',
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('opened'),
            ),
            (_) {},
          );
      await changed;
    });

    test('só o app do iPhone recebe arquivos', () async {
      expect(
        openedFilesFor(web: false, platform: TargetPlatform.iOS),
        isA<ChannelOpenedFiles>(),
      );
      expect(
        openedFilesFor(web: true, platform: TargetPlatform.iOS),
        isA<NoOpenedFiles>(),
      );
      const none = NoOpenedFiles();
      expect(none.available, isFalse);
      expect(await none.take(), isNull);
      expect(await none.changes.isEmpty, isTrue);
    });
  });

  group('a pasta do app', () {
    test('grava o arquivo, trocando o de mesmo nome', () async {
      final dir = await Directory.systemTemp.createTemp('pasta');
      addTearDown(() => dir.delete(recursive: true));
      final folder = AppFolder(available: true, directory: () async => dir);
      await folder.keep('a.json', utf8.encode('um'));
      await folder.keep('a.json', utf8.encode('dois'));
      expect(File('${dir.path}/a.json').readAsStringSync(), 'dois');
    });

    test('só no app do iPhone', () {
      expect(
        AppFolder.of(web: false, platform: TargetPlatform.iOS).available,
        isTrue,
      );
      expect(
        AppFolder.of(web: true, platform: TargetPlatform.iOS).available,
        isFalse,
      );
      expect(
        AppFolder.of(web: false, platform: TargetPlatform.android).available,
        isFalse,
      );
    });
  });

  group('no app', () {
    late FakeBackend backend;
    late _FakeOpenedFiles opened;

    Future<void> pump(
      WidgetTester tester, {
      List<Override> overrides = const [],
      bool local = true,
    }) async {
      backend = FakeBackend.seeded();
      opened = _FakeOpenedFiles();
      await pumpFullApp(
        tester,
        backend: backend,
        overrides: [
          if (local)
            localDataProvider.overrideWithValue(
              LocalData(
                store: LocalStore(InMemoryLocalDataStorage()),
                backend: backend,
                catalogVersion: 'catalog-x',
              ),
            ),
          openedFilesProvider.overrideWithValue(opened),
          ...overrides,
        ],
      );
    }

    testWidgets('o arquivo que abriu o app: confirma e importa', (
      tester,
    ) async {
      final file = _otherDeviceFile();
      backend = FakeBackend.seeded();
      opened = _FakeOpenedFiles()..next = file;
      await pumpFullApp(
        tester,
        backend: backend,
        overrides: [
          localDataProvider.overrideWithValue(
            LocalData(
              store: LocalStore(InMemoryLocalDataStorage()),
              backend: backend,
              catalogVersion: 'catalog-x',
            ),
          ),
          openedFilesProvider.overrideWithValue(opened),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byType(ImportDialog), findsOneWidget);
      expect(find.text(file.name), findsOneWidget);
      await tester.tap(find.text('Juntar com os dados deste aparelho'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Importar'));
      await tester.pumpAndSettle();
      expect(find.text('Dados importados.'), findsOneWidget);
      expect([
        for (final t in await backend.fetchTrainers()) t.name,
      ], contains('Gary'));
    });

    testWidgets('com o app aberto: o aviso e a volta ao app', (tester) async {
      await pump(tester);
      expect(find.byType(ImportDialog), findsNothing);

      opened
        ..next = _otherDeviceFile()
        ..notify();
      await tester.pumpAndSettle();
      expect(find.byType(ImportDialog), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(ImportDialog), findsNothing);

      // Um arquivo que não é do iShinyDex: o erro de sempre.
      opened.next = (name: 'x.json', bytes: utf8.encode('oi'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(ImportDialog), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('sem o modo local, nada acontece', (tester) async {
      await pump(tester, local: false);
      opened
        ..next = _otherDeviceFile()
        ..notify();
      await tester.pumpAndSettle();
      expect(find.byType(ImportDialog), findsNothing);
    });

    testWidgets('exportar grava na pasta e oferece compartilhar', (
      tester,
    ) async {
      final kept = <String>[];
      final shared = <String>[];
      await pump(
        tester,
        overrides: [
          appFolderProvider.overrideWithValue(_KeepingFolder(kept)),
          fileSharerProvider.overrideWithValue((
            bytes, {
            required name,
            required type,
            origin,
          }) async {
            shared.add(name);
            return ShareOutcome.shared;
          }),
        ],
      );
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('na pasta do app, no Arquivos'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Exportar dados'));
      await tester.tap(find.text('Exportar dados'));
      await tester.pumpAndSettle();
      expect(kept, [startsWith('ishinydex-')]);
      expect(find.text('Salvo em Arquivos › iShinyDex'), findsOneWidget);
      await tester.tap(find.text('Compartilhar'));
      await tester.pumpAndSettle();
      expect(shared, kept);
    });
  });
}

/// A pasta do app dos testes: anota o que foi gravado.
class _KeepingFolder extends AppFolder {
  _KeepingFolder(this.kept) : super(available: true);

  final List<String> kept;

  @override
  Future<void> keep(String name, Uint8List bytes) async => kept.add(name);
}
