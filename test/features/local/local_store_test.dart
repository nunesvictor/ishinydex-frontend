import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late InMemoryLocalDataStorage storage;
  late DateTime now;
  late LocalStore store;

  Map<String, dynamic> saved() =>
      jsonDecode(storage.data!) as Map<String, dynamic>;
  List<dynamic> savedRecords(String type) =>
      (saved()['records'] as Map<String, dynamic>)[type] as List;

  setUp(() {
    storage = InMemoryLocalDataStorage();
    now = DateTime.utc(2026, 10, 3, 12);
    store = LocalStore(storage, now: () => now);
  });

  Records records(List<Map<String, dynamic>> specimens) => {
    'specimens': specimens,
  };

  test('aparelho novo: sem registros', () async {
    expect(await store.load(), isEmpty);
  });

  test('carimba novos e alterados; mantém a data dos iguais', () async {
    expect(
      await store.save(
        records([
          {'id': 1, 'nickname': 'A'},
          {'id': 2, 'nickname': 'B'},
        ]),
        catalog: 'catalog-1',
      ),
      true,
    );
    final first = saved();
    expect(first['schemaVersion'], LocalStore.schemaVersion);
    expect(first['kind'], LocalStore.kind);
    expect(first['catalog'], 'catalog-1');
    expect(savedRecords('specimens').first, {
      'id': 1,
      'nickname': 'A',
      'updatedAt': '2026-10-03T12:00:00.000Z',
    });

    // Nada mudou: não grava de novo.
    expect(
      await store.save(
        records([
          {'id': 1, 'nickname': 'A'},
          {'id': 2, 'nickname': 'B'},
        ]),
        catalog: 'catalog-1',
      ),
      false,
    );

    now = DateTime.utc(2026, 10, 3, 13);
    await store.save(
      records([
        {'id': 1, 'nickname': 'A'},
        {'id': 2, 'nickname': 'Bê'},
      ]),
      catalog: 'catalog-1',
    );
    final [one, two] = savedRecords('specimens');
    expect((one as Map)['updatedAt'], '2026-10-03T12:00:00.000Z');
    expect((two as Map)['updatedAt'], '2026-10-03T13:00:00.000Z');
  });

  test('registro sumido vira marca; ao voltar, a marca sai', () async {
    await store.save(
      records([
        {'id': 1},
        {'id': 2},
      ]),
      catalog: 'c',
    );
    now = DateTime.utc(2026, 10, 4);
    await store.save(
      records([
        {'id': 1},
      ]),
      catalog: 'c',
    );
    expect(saved()['deleted'], {
      'specimens': {'2': '2026-10-04T00:00:00.000Z'},
    });

    await store.save(
      records([
        {'id': 1},
        {'id': 2},
      ]),
      catalog: 'c',
    );
    expect(saved()['deleted'], {'specimens': <String, String>{}});
  });

  test(
    'ler o arquivo devolve os registros sem as datas, e as mantém',
    () async {
      await store.save(
        records([
          {'id': 7, 'nickname': 'Saur'},
        ]),
        catalog: 'c',
      );
      now = DateTime.utc(2026, 10, 4);
      await store.save(records([]), catalog: 'c');

      final reopened = LocalStore(storage, now: () => DateTime.utc(2027));
      expect(await reopened.load(), {'specimens': <Map<String, dynamic>>[]});
      expect(reopened.deleted['specimens'], {'7': '2026-10-04T00:00:00.000Z'});

      await LocalStore(storage, now: () => now).save(
        records([
          {'id': 8},
        ]),
        catalog: 'c',
      );
      final again = LocalStore(storage, now: () => DateTime.utc(2027));
      expect(await again.load(), {
        'specimens': [
          {'id': 8},
        ],
      });
      // Reler e salvar o mesmo conteúdo não muda a data.
      await again.save(
        records([
          {'id': 8},
        ]),
        catalog: 'c',
      );
      expect(
        (savedRecords('specimens').single as Map)['updatedAt'],
        '2026-10-04T00:00:00.000Z',
      );
    },
  );

  group('shiny locks repetidos (#357)', () {
    Map<String, dynamic> lock(
      int id,
      String updatedAt, {
      String caption = 'Calyrex',
      List<int> forms = const [898, 10362],
      bool active = true,
    }) => {
      'id': id,
      'caption': caption,
      'description': '',
      'lockType': 'unobtainable',
      'active': active,
      'forms': forms,
      'updatedAt': updatedAt,
    };

    Map<String, dynamic> file(List<Map<String, dynamic>> locks) => {
      'kind': LocalStore.kind,
      'schemaVersion': LocalStore.schemaVersion,
      'catalog': 'c',
      'savedAt': '2026-10-01T00:00:00.000Z',
      'records': {'shinyLocks': locks},
      'deleted': <String, dynamic>{},
    };

    test('fica o mudado por último; as cópias viram exclusão', () async {
      storage.data = jsonEncode(
        file([
          lock(5, '2026-10-06T00:00:00.000Z'),
          // Desativado depois: é a cópia que vale.
          lock(9, '2026-10-16T00:00:00.000Z', active: false),
          lock(2, '2026-10-15T00:00:00.000Z', forms: [10362, 898]),
          // Outras formas: outro lock, mesmo com o mesmo nome.
          lock(7, '2026-10-01T00:00:00.000Z', forms: [898]),
        ]),
      );
      final records = await store.load();
      expect([for (final l in records['shinyLocks']!) l['id']], [9, 7]);
      expect(records['shinyLocks']!.first['active'], false);

      await store.save(records, catalog: 'c');
      expect(
        [for (final l in savedRecords('shinyLocks')) (l as Map)['id']],
        [9, 7],
      );
      expect((saved()['deleted'] as Map)['shinyLocks'], {
        '5': '2026-10-03T12:00:00.000Z',
        '2': '2026-10-03T12:00:00.000Z',
      });
    });

    test('no empate de datas, fica o de menor id', () async {
      storage.data = jsonEncode(
        file([
          lock(8, '2026-10-06T00:00:00.000Z'),
          lock(3, '2026-10-06T00:00:00.000Z'),
          lock(6, '2026-10-06T00:00:00.000Z'),
        ]),
      );
      final records = await store.load();
      expect([for (final l in records['shinyLocks']!) l['id']], [3]);
    });

    test('sem repetidos, nada muda', () async {
      storage.data = jsonEncode(
        file([
          lock(1, '2026-10-06T00:00:00.000Z'),
          lock(2, '2026-10-06T00:00:00.000Z', caption: 'Zarude'),
        ]),
      );
      expect((await store.load())['shinyLocks'], hasLength(2));
      expect(store.deleted, isEmpty);
    });
  });

  test('outro arquivo ou formato mais novo: DataFailure', () async {
    storage.data = jsonEncode({'kind': 'outra-coisa'});
    expect(store.load, throwsA(isA<DataFailure>()));
    storage.data = jsonEncode({
      'kind': LocalStore.kind,
      'schemaVersion': LocalStore.schemaVersion + 1,
    });
    expect(store.load, throwsA(isA<DataFailure>()));
  });

  testWidgets('SaveScheduler: uma gravação por rajada, depois do atraso', (
    tester,
  ) async {
    var saves = 0;
    final scheduler = SaveScheduler(
      delay: const Duration(milliseconds: 500),
      save: () async => saves++,
    )..schedule();
    await tester.pump(const Duration(milliseconds: 300));
    scheduler.schedule();
    await tester.pump(const Duration(milliseconds: 300));
    expect(saves, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(saves, 1);
  });

  test('PrefsLocalDataStorage lê e grava', () async {
    SharedPreferences.setMockInitialValues({});
    const prefs = PrefsLocalDataStorage();
    expect(await prefs.read(), isNull);
    await prefs.write('{"a":1}');
    expect(await prefs.read(), '{"a":1}');
  });

  group('limpeza das exclusões (#393)', () {
    // Um registro apagado em 3/10: a marca precisa chegar a todos os
    // aparelhos antes de sumir.
    Future<void> deleteOne() async {
      await store.save(
        records([
          {'id': 1},
          {'id': 2},
        ]),
        catalog: 'c',
      );
      await store.save(
        records([
          {'id': 1},
        ]),
        catalog: 'c',
      );
    }

    Map<String, dynamic> marks() => store.deleted['specimens']!;

    test('some quando todos sincronizaram depois da chegada', () async {
      store.markSynced('pc', DateTime.utc(2026, 10));
      await deleteOne();
      // O celular sincroniza e leva a marca ao Dropbox em 3/10.
      store.markSynced('phone', now);
      expect(store.arrived, {
        'specimens': {'2': '2026-10-03T12:00:00.000Z'},
      });
      // Dois meses depois, o PC ainda não sincronizou: a marca fica.
      store.markSynced('phone', DateTime.utc(2026, 12, 3));
      expect(marks(), contains('2'));
      // O PC sincroniza: todos já a receberam e passou o piso de 30 dias.
      store.markSynced('pc', DateTime.utc(2026, 12, 4));
      expect(marks(), isEmpty);
      expect(
        store.file(
          records([
            {'id': 1},
          ]),
          catalog: 'c',
        )['arrived'],
        {'specimens': <String, String>{}},
      );
    });

    test('fica pelo menos 30 dias depois de chegar', () async {
      await deleteOne();
      store
        ..markSynced('phone', now)
        ..markSynced('phone', DateTime.utc(2026, 10, 30));
      expect(marks(), contains('2'));
      store.markSynced('phone', DateTime.utc(2026, 11, 3));
      expect(marks(), isEmpty);
    });

    test('aparelho parado há mais de 6 meses deixa de contar', () async {
      await deleteOne();
      store
        ..markSynced('old', DateTime.utc(2026, 3))
        ..markSynced('phone', now);
      expect(store.synced.keys, ['phone']);
      store.markSynced('phone', DateTime.utc(2026, 11, 3));
      expect(marks(), isEmpty);
    });

    test('apagado de novo depois de voltar: chega de novo', () async {
      await deleteOne();
      store.markSynced('phone', now);
      await store.save(
        records([
          {'id': 1},
          {'id': 2},
        ]),
        catalog: 'c',
      );
      now = DateTime.utc(2026, 11, 20);
      await store.save(
        records([
          {'id': 1},
        ]),
        catalog: 'c',
      );
      store.markSynced('phone', now);
      expect(store.arrived['specimens'], {'2': '2026-11-20T00:00:00.000Z'});
      expect(marks(), contains('2'));
    });

    test('sem Dropbox: some depois de 6 meses', () async {
      await deleteOne();
      now = DateTime.utc(2027, 3);
      store.file(
        records([
          {'id': 1},
        ]),
        catalog: 'c',
      );
      expect(marks(), contains('2'));
      now = DateTime.utc(2027, 4, 10);
      store.file(
        records([
          {'id': 1},
        ]),
        catalog: 'c',
      );
      expect(marks(), isEmpty);
    });

    test('grava e lê as datas; o arquivo do schema 6 vem sem elas', () async {
      await deleteOne();
      store.markSynced('phone', now);
      expect(
        await store.save(
          records([
            {'id': 1},
          ]),
          catalog: 'c',
          force: true,
        ),
        true,
      );
      expect(saved()['devices'], {'phone': '2026-10-03T12:00:00.000Z'});
      final again = LocalStore(storage, now: () => now);
      await again.load();
      expect(again.synced, {'phone': '2026-10-03T12:00:00.000Z'});
      expect(again.arrived, store.arrived);

      final old = saved()
        ..['schemaVersion'] = 6
        ..remove('devices')
        ..remove('arrived');
      storage.data = jsonEncode(old);
      final six = LocalStore(storage, now: () => now);
      expect(await six.load(), isNotEmpty);
      expect(six.synced, isEmpty);
      expect(six.arrived, isEmpty);
    });
  });

  test(
    'arquivo do 7 (sem o idioma do save) abre e regrava no atual (#411)',
    () async {
      storage.data = jsonEncode({
        'kind': LocalStore.kind,
        'schemaVersion': 7,
        'catalog': 'c',
        'savedAt': '2026-10-01T00:00:00.000Z',
        'records': {
          'saves': [
            {
              'id': 1,
              'trainer': 1,
              'label': '',
              'updatedAt': '2026-10-01T00:00:00.000Z',
            },
          ],
        },
        'deleted': <String, dynamic>{},
      });
      final records = await store.load();
      expect(records['saves']!.single, isNot(contains('language')));
      await store.save({
        'saves': [
          {'id': 1, 'trainer': 1, 'label': '', 'language': 'en'},
        ],
      }, catalog: 'c');
      expect(saved()['schemaVersion'], LocalStore.schemaVersion);
      expect((savedRecords('saves').single as Map)['language'], 'en');
    },
  );
}
