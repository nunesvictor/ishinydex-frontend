import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:ishinydex/features/local/local_data_providers.dart';
import 'package:ishinydex/features/local/presentation/local_data_tiles.dart';
import 'package:ishinydex/features/sync/data/background_sync.dart';
import 'package:ishinydex/features/sync/data/native_login.dart';
import 'package:ishinydex/features/sync/data/sync_session.dart';
import 'package:ishinydex/features/sync/presentation/sync_page.dart';
import 'package:ishinydex/features/sync/sync_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../fixtures/catalog_fixture.dart';
import '../../helpers/helpers.dart';
import 'fake_dropbox.dart';

const _page = 'https://x.github.io/app/';

const _syncEnv = Env(localData: true, dropboxAppKey: 'chave');

const _pulled = 'Atualizado com as mudanças de outro aparelho.';

class _FakeBrowser implements Browser {
  @override
  Uri page = Uri.parse(_page);
  @override
  bool inPage = true;
  @override
  UrlLauncher get launch => throw UnimplementedError();
  final opened = <Uri>[];
  final replaced = <Uri>[];

  @override
  Future<void> open(Uri url) async => opened.add(url);

  @override
  void replace(Uri url) => replaced.add(url);
}

/// A janela de login do iOS dos testes: [back] diz para onde a página
/// voltou; sem ele, a pessoa fechou a janela.
class _FakeNativeLogin implements NativeLogin {
  Uri Function(Uri url)? back;
  final opened = <Uri>[];
  String? scheme;

  @override
  bool get available => true;

  @override
  Future<Uri?> authenticate(Uri url, {required String scheme}) async {
    opened.add(url);
    this.scheme = scheme;
    return back?.call(url);
  }
}

/// O iOS dos testes: guarda o pedido, que o teste roda como se o iOS
/// tivesse acordado o app (#500).
class _FakeBackgroundSync implements BackgroundSync {
  Future<bool> Function()? run;

  @override
  bool get available => true;

  @override
  Future<void> listen(Future<bool> Function() run) async => this.run = run;
}

void main() {
  late FakeDropbox dropbox;
  late _FakeBackgroundSync background;
  late InMemoryLocalDataStorage backgroundTimes;
  late _FakeBrowser browser;
  late SyncSessionStore sessions;
  late InMemoryLocalDataStorage devices;
  late FakeBackend backend;
  late LocalData data;

  setUp(() {
    dropbox = FakeDropbox();
    background = _FakeBackgroundSync();
    backgroundTimes = InMemoryLocalDataStorage();
    browser = _FakeBrowser();
    sessions = SyncSessionStore(InMemoryLocalDataStorage());
    devices = InMemoryLocalDataStorage();
    backend = FakeBackend.seeded();
    data = LocalData(
      store: LocalStore(InMemoryLocalDataStorage()),
      backend: backend,
      catalogVersion: 'catalog-x',
    );
  });

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Future<void> pumpApp(
    WidgetTester tester, {
    Env env = _syncEnv,
    Size size = compactSize,
    AppLanguage language = AppLanguage.pt,
  }) async {
    await pumpFullApp(
      tester,
      backend: backend,
      size: size,
      env: env,
      language: language,
      overrides: [
        localDataProvider.overrideWithValue(data),
        syncSessionStoreProvider.overrideWithValue(sessions),
        syncDioProvider.overrideWithValue(dropbox.dio()),
        browserProvider.overrideWithValue(browser),
        deviceStorageProvider.overrideWithValue(devices),
        backgroundSyncProvider.overrideWithValue(background),
        backgroundSyncStorageProvider.overrideWithValue(backgroundTimes),
      ],
    );
    // O start() roda numa microtask, depois do primeiro quadro.
    await tester.pumpAndSettle();
  }

  Future<void> openSync(WidgetTester tester) async {
    await openSettingsTab(tester);
    await tester.tap(find.text('Sincronização'));
    await tester.pumpAndSettle();
  }

  /// Volta do login do Dropbox: o app abre com `?code=...&state=...`.
  Future<void> returnFromLogin(WidgetTester tester) async {
    final url = await DropboxLogin(
      dio: dropbox.dio(),
      store: sessions,
      appKey: 'chave',
      redirectUri: _page,
    ).begin();
    browser.page = Uri.parse(
      '$_page?code=bom&state=${url.queryParameters['state']}',
    );
    await pumpApp(tester);
  }

  /// Já conectado (o login foi em outra abertura do app).
  Future<void> connected() =>
      sessions.write(const SyncSession(refreshToken: 'rt', account: 'V.'));

  Map<String, dynamic> otherDevice() {
    final other = LocalData(
      store: LocalStore(InMemoryLocalDataStorage()),
      backend: FakeBackend.local(
        Catalog.fromJson(catalogJson(), spriteBase: Env.defaultSpritesBaseUrl),
      )..addTrainer(name: 'Misty', trainerId: '222222'),
      catalogVersion: 'catalog-x',
    );
    return other.currentFile();
  }

  for (final size in [compactSize, expandedSize]) {
    testWidgets('desligada: explica e conecta ao Dropbox ($size)', (
      tester,
    ) async {
      await pumpApp(tester, size: size);
      await openSync(tester);
      expect(find.textContaining('só neste aparelho'), findsWidgets);
      expect(find.text('opcional'), findsOneWidget);
      await tester.tap(find.text('Conectar ao Dropbox'));
      await tester.pumpAndSettle();
      final url = browser.opened.single;
      expect(url.host, 'www.dropbox.com');
      expect(url.queryParameters['redirect_uri'], _page);
      expect((await sessions.read()).verifier, isNotNull);
    });
  }

  testWidgets('sem app key ou fora do modo local, não há sincronização', (
    tester,
  ) async {
    await pumpApp(tester, env: const Env(localData: true));
    await openSettingsTab(tester);
    expect(find.text('Exportar dados'), findsOneWidget);
    expect(find.text('Sincronização'), findsNothing);
  });

  testWidgets('volta do login sem dados no Dropbox: envia os daqui', (
    tester,
  ) async {
    await returnFromLogin(tester);
    expect(browser.replaced.single.toString(), _page);
    expect(find.text('Sincronização'), findsOneWidget);
    expect(find.text('Dropbox de Victor N.'), findsOneWidget);
    expect(find.text('Sincronizado agora há pouco'), findsOneWidget);
    expect(dropbox.content?['kind'], LocalStore.kind);
    expect((await sessions.read()).account, 'Victor N.');
  });

  testWidgets('primeira conexão com dados nos dois lados: pergunta', (
    tester,
  ) async {
    dropbox.put(otherDevice());
    await returnFromLogin(tester);
    expect(find.text('Já há dados no Dropbox'), findsOneWidget);
    expect(find.text('No Dropbox'), findsWidgets);
    await tester.tap(find.text('Usar só os do Dropbox'));
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect([for (final t in await backend.fetchTrainers()) t.name], ['Misty']);
    expect(find.textContaining('Sincronizado'), findsOneWidget);
    // A escolha foi do usuário: não há aviso de mudanças.
    expect(find.text(_pulled), findsNothing);
  });

  testWidgets(
    'primeira conexão: esperando a escolha, nenhum gatilho sincroniza (#444)',
    (tester) async {
      dropbox.put(otherDevice());
      await returnFromLogin(tester);
      expect(find.text('Já há dados no Dropbox'), findsOneWidget);
      final rev = dropbox.rev;

      // Volta ao app e muda algo no aparelho com a pergunta aberta.
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await backend.createTrainer(name: 'Brock', trainerId: '333333');
      await data.save();
      await tester.pump(SyncController.changeDelay);
      await tester.pumpAndSettle();

      // Nada foi enviado, e a pergunta continua.
      expect(dropbox.rev, rev);
      expect(find.text('Já há dados no Dropbox'), findsOneWidget);

      // A escolha vale: só os do Dropbox, sem a junção.
      await tester.tap(find.text('Usar só os do Dropbox'));
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(
        [for (final t in await backend.fetchTrainers()) t.name],
        ['Misty'],
      );
    },
  );

  testWidgets('primeira conexão: desconectar no meio não pergunta (#444)', (
    tester,
  ) async {
    dropbox
      ..put(otherDevice())
      ..onRequest = (options) {
        if (options.uri.path.endsWith('get_current_account')) {
          dropbox.onRequest = null;
          // No meio da navegação para a Sincronização, ainda sem Scaffold:
          // qualquer widget abaixo do ProviderScope serve.
          final below = find.descendant(
            of: find.byType(UncontrolledProviderScope),
            matching: find.byWidgetPredicate((_) => true),
          );
          unawaited(
            ProviderScope.containerOf(tester.element(below.first))
                .read(syncControllerProvider.notifier)
                .disconnect(),
          );
        }
      };
    await returnFromLogin(tester);
    expect(find.text('Já há dados no Dropbox'), findsNothing);
    expect(find.text('Conectar ao Dropbox'), findsOneWidget);
    expect((await sessions.read()).connected, isFalse);
  });

  testWidgets('primeira conexão: cancelar desconecta', (tester) async {
    dropbox.put(otherDevice());
    await returnFromLogin(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Conectar ao Dropbox'), findsOneWidget);
    expect((await sessions.read()).connected, isFalse);
  });

  testWidgets('primeira conexão sem diferença: só sincroniza', (tester) async {
    dropbox.put(data.currentFile());
    await returnFromLogin(tester);
    expect(find.text('Já há dados no Dropbox'), findsNothing);
    expect(find.textContaining('Sincronizado'), findsOneWidget);
  });

  testWidgets('primeira conexão: falha ao buscar a conta', (tester) async {
    dropbox
      ..forced = (status: 500, body: 'fora do ar')
      ..forcedOn = 'get_current_account';
    await returnFromLogin(tester);
    expect(find.text('Não foi possível sincronizar'), findsOneWidget);
    expect(
      find.text('Não foi possível sincronizar (500 fora do ar).'),
      findsOneWidget,
    );
  });

  testWidgets('em inglês: Ajustes e a tela de Sincronização', (tester) async {
    await pumpApp(tester, language: AppLanguage.en);
    expect(find.text('Specimens'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Your data'), findsOneWidget);
    expect(
      find.text('Off · your data stays on this device only'),
      findsOneWidget,
    );
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Sync with Dropbox'), findsOneWidget);
    expect(find.text('Connect to Dropbox'), findsOneWidget);
    expect(find.text('optional'), findsOneWidget);
  });

  testWidgets('primeira conexão em inglês', (tester) async {
    await pumpWidgetApp(
      tester,
      FirstSyncDialog(
        choice: (
          remote: (dexes: 1, specimens: 0, saves: 0, savedAt: DateTime(2026)),
          local: (dexes: 2, specimens: 1, saves: 1, savedAt: DateTime(2026)),
        ),
      ),
      locale: english,
    );
    expect(find.text("There's already data in Dropbox"), findsOneWidget);
    expect(find.text('Merge both (recommended)'), findsOneWidget);
    expect(find.textContaining('0 specimens'), findsOneWidget);
    expect(find.textContaining('1 specimen\n'), findsOneWidget);
  });

  testWidgets('login recusado: volta para Sincronização com o motivo', (
    tester,
  ) async {
    browser.page = Uri.parse('$_page?error=access_denied');
    await pumpApp(tester);
    expect(browser.replaced.single.toString(), _page);
    expect(find.text('Conectar ao Dropbox'), findsOneWidget);
    expect(find.text('O login no Dropbox foi recusado.'), findsOneWidget);
  });

  testWidgets('código recusado pelo Dropbox: mostra o motivo dele', (
    tester,
  ) async {
    final url = await DropboxLogin(
      dio: dropbox.dio(),
      store: sessions,
      appKey: 'chave',
      redirectUri: _page,
    ).begin();
    browser.page = Uri.parse(
      '$_page?code=velho&state=${url.queryParameters['state']}',
    );
    await pumpApp(tester);
    expect(find.text('Conectar ao Dropbox'), findsOneWidget);
    expect(find.text('refresh token is invalid or revoked'), findsOneWidget);
  });

  group('app nativo: login colando o código (#420)', () {
    setUp(() => browser.inPage = false);

    Future<void> openLogin(WidgetTester tester) async {
      await pumpApp(tester);
      await openSync(tester);
      await tester.tap(find.text('Conectar ao Dropbox'));
      await tester.pumpAndSettle();
    }

    Future<void> paste(WidgetTester tester, String code) async {
      await tester.enterText(find.byType(TextField), code);
      await tester.pump();
      await tester.tap(find.text('Concluir'));
      await tester.pumpAndSettle();
    }

    for (final size in [compactSize, expandedSize]) {
      testWidgets('abre o Dropbox sem retorno e pede o código ($size)', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        await openLogin(tester);
        final url = browser.opened.single;
        expect(url.host, 'www.dropbox.com');
        expect(url.queryParameters, isNot(contains('redirect_uri')));
        expect(url.queryParameters, isNot(contains('state')));
        expect(find.text('Cole o código do Dropbox'), findsOneWidget);
        final finish = find.widgetWithText(FilledButton, 'Concluir');
        expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      });
    }

    testWidgets('código certo: conecta e envia os dados daqui', (tester) async {
      await openLogin(tester);
      await paste(tester, '  bom ');
      expect(find.text('Cole o código do Dropbox'), findsNothing);
      expect(find.textContaining('Dropbox de'), findsOneWidget);
      expect((await sessions.read()).refreshToken, startsWith('rt-'));
      expect(dropbox.content, isNotNull);
    });

    testWidgets('Enter no campo também conclui; vazio, não', (tester) async {
      await openLogin(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Cole o código do Dropbox'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'bom');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((await sessions.read()).connected, isTrue);
    });

    testWidgets('código errado: mostra o motivo e deixa tentar de novo', (
      tester,
    ) async {
      await openLogin(tester);
      await paste(tester, 'velho');
      expect(find.text('refresh token is invalid or revoked'), findsOneWidget);
      expect(find.text('Cole o código do Dropbox'), findsOneWidget);
      await paste(tester, 'bom');
      expect((await sessions.read()).connected, isTrue);
    });

    testWidgets('o app reabre no meio do login: volta a pedir o código', (
      tester,
    ) async {
      await DropboxLogin(
        dio: dropbox.dio(),
        store: sessions,
        appKey: 'chave',
      ).begin();
      await pumpApp(tester);
      await openSync(tester);
      expect(find.text('Cole o código do Dropbox'), findsOneWidget);
    });

    testWidgets('abrir de novo e cancelar', (tester) async {
      await openLogin(tester);
      await tester.tap(find.text('Abrir o Dropbox de novo'));
      await tester.pumpAndSettle();
      expect(browser.opened, hasLength(2));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Conectar ao Dropbox'), findsOneWidget);
      expect((await sessions.read()).verifier, isNull);
    });

    testWidgets('sem o login começado neste aparelho: avisa', (tester) async {
      await openLogin(tester);
      await sessions.write(const SyncSession());
      await paste(tester, 'bom');
      expect(find.text('Cole o código do Dropbox'), findsOneWidget);
      expect(
        find.text(
          'O login no Dropbox não foi iniciado neste aparelho. Tente de novo.',
        ),
        findsOneWidget,
      );
      expect((await sessions.read()).connected, isFalse);
    });

    testWidgets('em inglês', (tester) async {
      await pumpApp(tester, language: AppLanguage.en);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect to Dropbox'));
      await tester.pumpAndSettle();
      expect(find.text('Paste the Dropbox code'), findsOneWidget);
      expect(find.text('Open Dropbox again'), findsOneWidget);
    });
  });

  group('app nativo: janela de login do iOS (#421)', () {
    const bridge = 'https://x.github.io/app/dropbox/';
    const windowEnv = Env(
      localData: true,
      dropboxAppKey: 'chave',
      dropboxRedirectUrl: bridge,
    );
    late _FakeNativeLogin login;

    setUp(() {
      browser.inPage = false;
      login = _FakeNativeLogin();
    });

    Future<void> tapConnect(WidgetTester tester) async {
      await pumpFullApp(
        tester,
        backend: backend,
        env: windowEnv,
        overrides: [
          localDataProvider.overrideWithValue(data),
          syncSessionStoreProvider.overrideWithValue(sessions),
          syncDioProvider.overrideWithValue(dropbox.dio()),
          browserProvider.overrideWithValue(browser),
          deviceStorageProvider.overrideWithValue(devices),
          nativeLoginProvider.overrideWithValue(login),
        ],
      );
      await tester.pumpAndSettle();
      await openSync(tester);
      await tester.tap(find.text('Conectar ao Dropbox'));
      await tester.pumpAndSettle();
    }

    testWidgets('volta sozinha pela ponte e conecta', (tester) async {
      login.back = (url) => Uri.parse(
        'ishinydex://dropbox?code=bom&state=${url.queryParameters['state']}',
      );
      await tapConnect(tester);
      final url = login.opened.single;
      expect(url.queryParameters['redirect_uri'], bridge);
      expect(login.scheme, 'ishinydex');
      expect(browser.opened, isEmpty);
      expect(find.textContaining('Dropbox de'), findsOneWidget);
      expect((await sessions.read()).refreshToken, startsWith('rt-'));
    });

    testWidgets('fechar a janela: tudo como antes', (tester) async {
      await tapConnect(tester);
      expect(find.text('Conectar ao Dropbox'), findsOneWidget);
      expect((await sessions.read()).verifier, isNull);
      expect(find.text('Cole o código do Dropbox'), findsNothing);
    });

    testWidgets('volta sem código: nada muda', (tester) async {
      login.back = (_) => Uri.parse('ishinydex://dropbox');
      await tapConnect(tester);
      expect(find.text('Conectar ao Dropbox'), findsOneWidget);
      expect((await sessions.read()).connected, isFalse);
    });

    testWidgets('login recusado: mostra o motivo', (tester) async {
      login.back = (_) => Uri.parse(
        'ishinydex://dropbox?error=access_denied&error_description=negado',
      );
      await tapConnect(tester);
      expect(find.textContaining('negado'), findsOneWidget);
      expect((await sessions.read()).connected, isFalse);
    });

    testWidgets('a janela falha: avisa', (tester) async {
      login.back = (_) => throw PlatformException(code: 'failed');
      await tapConnect(tester);
      expect(find.text('Conectar ao Dropbox'), findsOneWidget);
      expect((await sessions.read()).verifier, isNull);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
    });

    testWidgets('a reserva: colar o código, sem a ponte', (tester) async {
      await tapConnect(tester);
      await tester.tap(find.text('Não voltou ao app? Colar o código'));
      await tester.pumpAndSettle();
      final url = browser.opened.single;
      expect(url.queryParameters, isNot(contains('redirect_uri')));
      expect(find.text('Cole o código do Dropbox'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'bom');
      await tester.pump();
      await tester.tap(find.text('Concluir'));
      await tester.pumpAndSettle();
      expect((await sessions.read()).connected, isTrue);
    });
  });

  testWidgets('sem internet na volta do login: avisa', (tester) async {
    dropbox.offline = true;
    await returnFromLogin(tester);
    expect(find.text('Sem conexão com o Dropbox.'), findsOneWidget);
  });

  testWidgets('conectado: sincroniza ao abrir e mostra em Ajustes', (
    tester,
  ) async {
    await connected();
    await pumpApp(tester);
    expect(dropbox.file, isNotNull);
    // Em dia: sem selo na navegação.
    expect(find.byType(Badge), findsNothing);
    await openSettingsTab(tester);
    expect(find.text('Sincronizado agora há pouco'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
    await tester.tap(find.text('Sincronização'));
    await tester.pumpAndSettle();
    expect(find.text('Dropbox de V.'), findsOneWidget);
  });

  for (final size in [compactSize, expandedSize]) {
    testWidgets('problemas no sync: selo em Ajustes ($size)', (tester) async {
      await connected();
      dropbox.offline = true;
      await pumpApp(tester, size: size);
      // Sem conexão: só um ponto, sem texto.
      final dot = tester.widget<Badge>(find.byType(Badge));
      expect(dot.label, isNull);
      expect(find.bySemanticsLabel(RegExp('sem conexão')), findsOneWidget);

      dropbox
        ..offline = false
        ..revoked = true
        ..forced = (status: 401, body: {'error_summary': 'expired'});
      await tester.runAsync(
        containerOf(tester).read(syncControllerProvider.notifier).sync,
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Badge, '!'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('com erro')), findsOneWidget);

      // Em Ajustes, a linha da sincronização mostra o erro.
      await openSettingsTab(tester);
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'Sincronização'),
      );
      expect(tile.tileColor, isNotNull);
      expect(find.text('Não foi possível sincronizar'), findsOneWidget);
    });
  }

  testWidgets('mudança no aparelho: sincroniza alguns segundos depois', (
    tester,
  ) async {
    await connected();
    await pumpApp(tester);
    final rev = dropbox.rev;
    await backend.createTrainer(name: 'Brock', trainerId: '333333');
    await data.save();
    await tester.pump(SyncController.changeDelay);
    await tester.pumpAndSettle();
    expect(dropbox.rev, isNot(rev));
    expect(utf8.decode(dropbox.file!), contains('Brock'));
    // Só enviou: nada chegou de outro aparelho.
    expect(find.text(_pulled), findsNothing);
  });

  testWidgets('ao voltar para o app, sincroniza', (tester) async {
    await connected();
    await pumpApp(tester);
    dropbox.put(otherDevice());
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect([
      for (final t in await backend.fetchTrainers()) t.name,
    ], contains('Misty'));
    // A tela se atualizou sozinha; um aviso curto diz por quê.
    expect(find.text(_pulled), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text(_pulled), findsNothing);

    // De novo, sem nada novo: sem aviso.
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_pulled), findsNothing);
  });

  testWidgets('o iOS acorda o app: sincroniza e mostra quando (#500)', (
    tester,
  ) async {
    await connected();
    await pumpApp(tester);
    await openSync(tester);
    expect(find.textContaining('segundo plano'), findsNothing);
    dropbox.put(otherDevice());

    final ok = await tester.runAsync(background.run!);
    await tester.pumpAndSettle();

    expect(ok, isTrue);
    expect([
      for (final t in await backend.fetchTrainers()) t.name,
    ], contains('Misty'));
    expect(await backgroundTimes.read(), isNotNull);
    expect(
      find.text('Último sync em segundo plano: agora há pouco'),
      findsOneWidget,
    );
  });

  testWidgets('sync em segundo plano: guardado entre aberturas, em inglês', (
    tester,
  ) async {
    await connected();
    await backgroundTimes.write(DateTime.now().toIso8601String());
    await pumpApp(tester, language: AppLanguage.en);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Last background sync: just now'), findsOneWidget);
  });

  testWidgets('sync em segundo plano sem conexão ou com falha: não', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(await tester.runAsync(background.run!), isFalse);

    await connected();
    dropbox.offline = true;
    await pumpApp(tester);
    expect(await tester.runAsync(background.run!), isFalse);
    expect(await backgroundTimes.read(), isNull);
  });

  testWidgets('puxar a lista de dexes sincroniza', (tester) async {
    await connected();
    await pumpApp(tester);
    await tester.tap(find.text('PersonalDex').last);
    await tester.pumpAndSettle();
    dropbox.put(otherDevice());
    await tester.fling(find.byType(GridView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect([
      for (final t in await backend.fetchTrainers()) t.name,
    ], contains('Misty'));
  });

  testWidgets('sem conexão e acesso revogado: avisa', (tester) async {
    await connected();
    await pumpApp(tester);
    await openSync(tester);
    dropbox.offline = true;
    await tester.tap(find.text('Sincronizar agora'));
    await tester.pumpAndSettle();
    expect(find.text('Sem conexão com o Dropbox.'), findsOneWidget);
    expect(find.text('Sem conexão · sincroniza quando voltar'), findsOneWidget);

    dropbox
      ..offline = false
      ..revoked = true
      ..forced = (status: 401, body: {'error_summary': 'expired'});
    await tester.tap(find.text('Sincronizar agora'));
    await tester.pumpAndSettle();
    expect(find.textContaining('expirou ou foi revogado'), findsOneWidget);
  });

  testWidgets('arquivo do Dropbox inválido: mostra o motivo', (tester) async {
    await connected();
    dropbox.put({'kind': 'outro'});
    await pumpApp(tester);
    await openSync(tester);
    expect(
      find.text('Não é um arquivo de dados do iShinyDex.'),
      findsOneWidget,
    );
  });

  testWidgets('desconectar pede confirmação', (tester) async {
    await connected();
    await pumpApp(tester);
    await openSync(tester);
    await tester.tap(find.text('Desconectar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Desconectar'));
    await tester.pumpAndSettle();
    expect(find.text('Conectar ao Dropbox'), findsOneWidget);
    expect((await sessions.read()).connected, isFalse);
  });

  testWidgets('importar com o Dropbox ligado avisa que sobe junto', (
    tester,
  ) async {
    await pumpWidgetApp(
      tester,
      ImportDialog(
        name: 'a.json',
        summary: LocalData.summarize(data.currentFile()),
        syncing: true,
      ),
    );
    expect(
      find.text('Com o Dropbox ligado, o resultado também vai para lá.'),
      findsOneWidget,
    );
  });

  testWidgets('sem Dropbox, puxar a lista só recarrega', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('PersonalDex').last);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(GridView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(dropbox.requests, isEmpty);
  });

  group('desconectar durante um sync (#444)', () {
    late SyncController controller;

    Future<void> syncAndDisconnect(
      WidgetTester tester, {
      bool failAfter = false,
    }) async {
      await connected();
      await pumpApp(tester);
      controller = containerOf(tester).read(syncControllerProvider.notifier);
      dropbox.beforeUpload = () {
        unawaited(controller.disconnect());
        if (failAfter) {
          // Outro aparelho enviou antes (conflito) e a rede caiu: a nova
          // tentativa falha, já desconectado.
          dropbox
            ..put(otherDevice())
            ..offline = true;
        }
      };
      await backend.createTrainer(name: 'Brock', trainerId: '333333');
      // Tempo real: no tempo simulado do teste, os timers do Dio não andam.
      await tester.runAsync(controller.sync);
      await tester.pumpAndSettle();
    }

    Future<void> expectOff(WidgetTester tester) async {
      final state = containerOf(tester).read(syncControllerProvider);
      expect(state.connected, isFalse);
      expect(state.phase, SyncPhase.off);
      expect(state.lastSync, isNull);
      expect(state.error, isNull);
      final session = await sessions.read();
      expect(session.connected, isFalse);
      expect(session.lastSync, isNull);
      await openSync(tester);
      expect(find.text('Conectar ao Dropbox'), findsOneWidget);
      expect(find.textContaining('Sincronizado'), findsNothing);
    }

    testWidgets('o fim do sync não grava a sessão nem o estado', (
      tester,
    ) async {
      await syncAndDisconnect(tester);
      await expectOff(tester);
    });

    testWidgets('uma falha depois de desconectar não aparece', (tester) async {
      await syncAndDisconnect(tester, failAfter: true);
      await expectOff(tester);
    });
  });

  testWidgets('pedidos durante um sync viram mais uma volta', (tester) async {
    await connected();
    await pumpApp(tester);
    final controller = containerOf(tester)
        .read(syncControllerProvider.notifier);
    // Um pedido no meio do envio: depois desta volta, vem outra.
    dropbox.beforeUpload = () => unawaited(controller.sync());
    await backend.createTrainer(name: 'Brock', trainerId: '333333');
    // Tempo real: no tempo simulado do teste, os timers do Dio não andam.
    await tester.runAsync(controller.sync);
    await tester.pumpAndSettle();
    // Ao abrir, a volta pedida e a seguinte.
    expect(
      dropbox.requests.where((r) => r.uri.path.endsWith('get_metadata')),
      hasLength(3),
    );
  });

  test('describeLastSync e describeSync', () {
    final now = DateTime(2026, 10, 6, 12);
    expect(describeLastSync(ptText, now, now), 'agora há pouco');
    expect(
      describeLastSync(ptText, now.subtract(const Duration(minutes: 5)), now),
      'há 5 min',
    );
    expect(
      describeLastSync(ptText, DateTime(2026, 10, 6, 9, 12), now),
      'hoje às 09:12',
    );
    expect(
      describeLastSync(ptText, DateTime(2026, 10, 3, 21, 40), now),
      '03/10 às 21:40',
    );
    expect(
      describeSync(
        ptText,
        const SyncState(connected: true, phase: SyncPhase.idle),
      ),
      'Conectada',
    );
    expect(
      describeSync(
        ptText,
        SyncState(connected: true, phase: SyncPhase.idle, lastSync: now),
        now: now,
      ),
      'Sincronizado agora há pouco',
    );
    expect(
      describeSync(
        ptText,
        const SyncState(connected: true, phase: SyncPhase.syncing),
      ),
      'Sincronizando…',
    );
    // Em inglês, o formato de data e hora do idioma.
    expect(
      describeLastSync(enText, DateTime(2026, 10, 3, 21, 40), now),
      '10/3 at 21:40',
    );
    expect(
      describeLastSync(enText, now.subtract(const Duration(minutes: 5)), now),
      '5 min ago',
    );
  });

  test('padrões: sessão no shared_preferences, numa chave própria', () {
    final container = createContainer();
    final store = container.read(syncSessionStoreProvider);
    expect((store.storage as PrefsLocalDataStorage).key, 'ishinydex.sync');
    expect(container.read(syncDioProvider).options.baseUrl, isEmpty);
    expect(container.read(browserProvider), isA<Browser>());
    expect(
      (container.read(deviceStorageProvider) as PrefsLocalDataStorage).key,
      'ishinydex.device',
    );
  });

  test('id do aparelho: criado uma vez e guardado (#393)', () async {
    final storage = InMemoryLocalDataStorage();
    final id = await deviceId(storage, random: Random(1));
    expect(id, matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(await deviceId(storage), id);
    expect(await deviceId(InMemoryLocalDataStorage()), hasLength(16));
  });

  test('o navegador de verdade só existe no navegador', () async {
    const real = Browser(inPage: true);
    expect(real.page, Uri.base);
    await expectLater(real.open(Uri.parse(_page)), throwsUnsupportedError);
    expect(() => real.replace(Uri.parse(_page)), throwsUnsupportedError);
    expect(const Browser().inPage, isFalse);
  });

  test('no app nativo, abre a URL no navegador do sistema (#420)', () async {
    final launched = <(Uri, LaunchMode)>[];
    final native = Browser(
      launch: (url, {mode = LaunchMode.platformDefault}) async {
        launched.add((url, mode));
        return true;
      },
    );
    await native.open(Uri.parse(_page));
    expect(launched.single, (Uri.parse(_page), LaunchMode.externalApplication));
  });
}
