import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/core/web/browser.dart' as browser;
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/local/local_data_providers.dart';
import 'package:ishinydex/features/sync/data/background_sync.dart';
import 'package:ishinydex/features/sync/data/dropbox_client.dart';
import 'package:ishinydex/features/sync/data/native_login.dart';
import 'package:ishinydex/features/sync/data/sync_session.dart';
import 'package:ishinydex/features/sync/domain/sync_engine.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre uma URL fora do app (o `launchUrl` do `url_launcher`).
typedef UrlLauncher = Future<bool> Function(Uri url, {LaunchMode mode});

/// A página do app no navegador: o endereço atual, sair para outro (login
/// do Dropbox) e trocar o da barra sem recarregar. Nos testes, um falso.
///
/// No app nativo ([inPage] falso) não há página: [open] abre a URL no
/// navegador do sistema, e o login do Dropbox não volta sozinho (#420).
class Browser {
  const Browser({this.inPage = kIsWeb, this.launch = launchUrl});

  final bool inPage;
  final UrlLauncher launch;

  Uri get page => Uri.base;

  Future<void> open(Uri url) async {
    if (inPage) return browser.openUrl(url.toString());
    await launch(url, mode: LaunchMode.externalApplication);
  }

  void replace(Uri url) => browser.replaceUrl(url.toString());
}

final browserProvider = Provider<Browser>((ref) => const Browser());

/// A janela de login do iOS (#421).
final nativeLoginProvider = Provider<NativeLogin>(
  (ref) => nativeLoginFor(web: kIsWeb, platform: defaultTargetPlatform),
);

/// Onde fica o id deste aparelho (#393): numa chave própria, para
/// sobreviver ao "Desconectar".
final deviceStorageProvider = Provider<LocalDataStorage>(
  (ref) => const PrefsLocalDataStorage(key: 'ishinydex.device'),
);

/// O id deste aparelho, criado no primeiro sync: 16 caracteres aleatórios.
Future<String> deviceId(LocalDataStorage storage, {Random? random}) async {
  if (await storage.read() case final id?) return id;
  final rng = random ?? Random.secure();
  const digits = '0123456789abcdef';
  final id = String.fromCharCodes([
    for (var i = 0; i < 16; i++) digits.codeUnitAt(rng.nextInt(16)),
  ]);
  await storage.write(id);
  return id;
}

/// O sync em segundo plano do iOS (#500).
final backgroundSyncProvider = Provider<BackgroundSync>(
  (ref) => backgroundSyncFor(web: kIsWeb, platform: defaultTargetPlatform),
);

/// Quando foi o último sync em segundo plano que deu certo (#500), para a
/// tela de Sincronização.
final backgroundSyncStorageProvider = Provider<LocalDataStorage>(
  (ref) => const PrefsLocalDataStorage(key: 'ishinydex.sync.background'),
);

final syncSessionStoreProvider = Provider<SyncSessionStore>(
  (ref) => SyncSessionStore(const PrefsLocalDataStorage(key: 'ishinydex.sync')),
);

/// O Dio do Dropbox: sem a base e os interceptadores da API do servidor.
final syncDioProvider = Provider<Dio>((ref) => Dio());

enum SyncPhase {
  /// Sem Dropbox: os dados ficam só no aparelho.
  off,

  /// Conectado e em dia.
  idle,
  syncing,

  /// Sem conexão: as mudanças ficam no aparelho até a próxima vez.
  offline,

  /// Falhou ([SyncState.error] diz o motivo).
  error,
}

/// Resumos dos dois lados, para a primeira conexão com dados nos dois.
typedef FirstSyncChoice = ({DataFileSummary remote, DataFileSummary local});

class SyncState {
  const SyncState({
    this.phase = SyncPhase.off,
    this.account,
    this.lastSync,
    this.error,
    this.connected = false,
    this.firstSync,
    this.pulls = 0,
    this.awaitingCode = false,
    this.lastBackground,
  });

  final SyncPhase phase;
  final String? account;
  final DateTime? lastSync;
  final Problem? error;
  final bool connected;

  /// Primeira conexão com dados nos dois lados: espera a escolha
  /// ([SyncController.resolveFirstSync]).
  final FirstSyncChoice? firstSync;

  /// Quantos syncs trouxeram mudanças de outro aparelho (para avisar: cada
  /// aumento é um aviso).
  final int pulls;

  /// App nativo: o login do Dropbox foi aberto no navegador e espera o
  /// código que a pessoa cola ([SyncController.pasteCode]).
  final bool awaitingCode;

  /// O último sync em segundo plano que deu certo (#500).
  final DateTime? lastBackground;

  SyncState copyWith({
    SyncPhase? phase,
    String? account,
    DateTime? lastSync,
    Problem? error,
    FirstSyncChoice? firstSync,
    int? pulls,
    DateTime? lastBackground,
  }) => SyncState(
    phase: phase ?? this.phase,
    account: account ?? this.account,
    lastSync: lastSync ?? this.lastSync,
    error: error,
    connected: connected,
    firstSync: firstSync,
    pulls: pulls ?? this.pulls,
    awaitingCode: awaitingCode,
    lastBackground: lastBackground ?? this.lastBackground,
  );
}

final syncControllerProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

/// O sync com o Dropbox visto pela interface: conectar (login), sincronizar
/// (ao abrir o app, depois de mudanças e quando pedido) e desconectar.
class SyncController extends Notifier<SyncState> {
  /// Espera depois de uma mudança antes de sincronizar (uma rajada de
  /// mudanças vira um sync só).
  static const changeDelay = Duration(seconds: 3);

  bool _running = false;
  bool _again = false;

  /// Sobe a cada [disconnect]. Um sync que começou antes (e termina depois)
  /// vê o número mudado e não grava nada: nem a sessão, nem o estado (#444).
  int _connection = 0;
  Timer? _debounce;
  DropboxClient? _client;

  @override
  SyncState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const SyncState();
  }

  Env get _env => ref.read(envProvider);
  SyncSessionStore get _store => ref.read(syncSessionStoreProvider);
  Browser get _browser => ref.read(browserProvider);

  /// A página do app, sem consulta nem rota: para onde o login volta.
  Uri get redirectUri {
    final page = _browser.page;
    return Uri(
      scheme: page.scheme,
      host: page.host,
      port: page.hasPort ? page.port : null,
      path: page.path,
    );
  }

  /// App nativo com a janela de login do iOS e a página de ponte (#421):
  /// o login volta sozinho. Sem elas, o código é colado (#420).
  bool get windowLogin =>
      !_browser.inPage &&
      _env.dropboxRedirectUrl != null &&
      ref.read(nativeLoginProvider).available;

  /// Na web, volta para a página; no app nativo, pela ponte (#421) ou, com
  /// [paste] (ou sem a ponte), sem volta: o Dropbox mostra o código.
  DropboxLogin _login({bool paste = false}) => DropboxLogin(
    dio: ref.read(syncDioProvider),
    store: _store,
    appKey: _env.dropboxAppKey!,
    redirectUri: _browser.inPage
        ? redirectUri.toString()
        : (!paste && windowLogin ? _env.dropboxRedirectUrl : null),
  );

  /// Na abertura do app: conclui um login que voltou do Dropbox e
  /// sincroniza. Sem Dropbox neste build, não faz nada.
  Future<void> start() async {
    if (!_env.syncAvailable) return;
    var connecting = false;
    try {
      connecting = await _login().finish(_browser.page);
    } on Exception catch (error) {
      _browser.replace(redirectUri);
      state = SyncState(phase: SyncPhase.error, error: _loginProblem(error));
      ref.read(routerProvider).go(Routes.sync);
      return;
    }
    if (connecting) _browser.replace(redirectUri);
    await _resume(connecting: connecting);
  }

  /// Do login, o problema já diz o que houve (recusado, outro aparelho); se
  /// o Dropbox recusou o código, vale o motivo dele.
  static Problem _loginProblem(Exception error) => switch (error) {
    DropboxAuthException(:final problem?) => problem,
    DropboxAuthException(:final message) => Problem.dropboxLoginRefused(
      message,
    ),
    _ => _problem(error),
  };

  /// Com a sessão gravada: liga o sync e sincroniza (na primeira conexão,
  /// [_firstSync]). Sem sessão, nada; no app nativo com um login aberto, a
  /// tela volta a pedir o código (o iOS pode ter fechado o app enquanto a
  /// pessoa estava no Dropbox).
  Future<void> _resume({required bool connecting}) async {
    final session = await _store.read();
    if (!session.connected) {
      if (!_browser.inPage && session.verifier != null) {
        state = const SyncState(awaitingCode: true);
      }
      return;
    }
    ref.read(localDataProvider)!.onChanged = _onLocalChange;
    final background = await ref.read(backgroundSyncStorageProvider).read();
    state = SyncState(
      phase: SyncPhase.idle,
      account: session.account,
      lastSync: session.lastSync,
      connected: true,
      lastBackground: background == null ? null : DateTime.tryParse(background),
    );
    if (connecting) {
      ref.read(routerProvider).go(Routes.sync);
      await _firstSync();
    } else {
      await sync();
    }
  }

  /// Sai para o login do Dropbox (o app recarrega na volta: ver [start]).
  /// No app nativo, abre na janela de login do iOS, que volta sozinha
  /// (#421); sem ela, como em [connectWithCode].
  Future<void> connect() async {
    if (!_browser.inPage) {
      return windowLogin ? await _connectInWindow() : await connectWithCode();
    }
    await _browser.open(await _login().begin());
  }

  /// App nativo: o login abre no navegador do sistema, e a tela espera o
  /// código que o Dropbox mostra no fim (#420). Com a janela de login, é a
  /// reserva para quando a volta falha.
  Future<void> connectWithCode() async {
    final url = await _login(paste: true).begin();
    state = const SyncState(awaitingCode: true);
    await _browser.open(url);
  }

  /// A janela de login do iOS (#421): o Dropbox volta para a página de
  /// ponte, que repassa o código ao esquema do app, e a janela o entrega.
  Future<void> _connectInWindow() async {
    final login = _login();
    final Uri? back;
    try {
      back = await ref
          .read(nativeLoginProvider)
          .authenticate(await login.begin(), scheme: 'ishinydex');
    } on Exception catch (error) {
      await _store.write(const SyncSession());
      state = SyncState(phase: SyncPhase.error, error: _problem(error));
      return;
    }
    // Fechou a janela: tudo como antes.
    if (back == null) {
      await _store.write(const SyncSession());
      return;
    }
    try {
      if (!await login.finish(back)) return;
    } on Exception catch (error) {
      state = SyncState(phase: SyncPhase.error, error: _loginProblem(error));
      return;
    }
    await _resume(connecting: true);
  }

  /// App nativo: conclui o login com o código que a pessoa colou. Código
  /// recusado → o motivo na tela, ainda esperando o código.
  Future<void> pasteCode(String code) async {
    try {
      await _login(paste: true).finishWithCode(code);
    } on Exception catch (error) {
      state = SyncState(
        phase: SyncPhase.error,
        error: _loginProblem(error),
        awaitingCode: true,
      );
      return;
    }
    await _resume(connecting: true);
  }

  /// Desiste do login que esperava o código.
  Future<void> cancelCode() async {
    await _store.write(const SyncSession());
    state = const SyncState();
  }

  /// Esquece a conexão; os dados continuam no aparelho e no Dropbox.
  Future<void> disconnect() async {
    _connection++;
    _debounce?.cancel();
    _client = null;
    ref.read(localDataProvider)!.onChanged = null;
    await _store.write(const SyncSession());
    state = const SyncState();
  }

  /// Logo depois de conectar: busca o nome da conta e, se houver dados nos
  /// dois lados, pergunta o que fazer ([SyncState.firstSync]).
  Future<void> _firstSync() async {
    final connection = _connection;
    bool stale() => connection != _connection;
    state = state.copyWith(phase: SyncPhase.syncing);
    try {
      final client = await _clientFor();
      final account = await client.accountName();
      final session = await _store.read();
      // Desconectou enquanto buscava a conta: nada a gravar nem perguntar.
      // A conferência fica entre ler e gravar: sem nenhum `await` no meio,
      // um disconnect não cabe ali.
      if (stale()) return;
      await _store.write(
        SyncSession(refreshToken: session.refreshToken, account: account),
      );
      final remote = await client.download();
      if (stale()) return;
      final local = ref.read(localDataProvider)!.currentFile();
      if (remote != null && _hasRecords(local)) {
        final remoteFile = LocalData.read(remote.bytes);
        if (!SyncEngine.sameData(local, remoteFile)) {
          state = state.copyWith(
            phase: SyncPhase.idle,
            account: account,
            firstSync: (
              remote: LocalData.summarize(remoteFile),
              local: LocalData.summarize(local),
            ),
          );
          return;
        }
      }
      state = state.copyWith(account: account);
    } on Exception catch (error) {
      if (!stale()) _fail(error);
      return;
    }
    await sync(notify: false);
  }

  static bool _hasRecords(Map<String, dynamic> file) =>
      (file['records'] as Map<String, dynamic>).values.any(
        (list) => (list as List).isNotEmpty,
      );

  /// A escolha da primeira conexão; `null` cancela (desconecta).
  Future<void> resolveFirstSync(FirstSync? mode) async {
    if (mode == null) return await disconnect();
    state = state.copyWith();
    await sync(mode: mode, notify: false);
  }

  void _onLocalChange() {
    _debounce?.cancel();
    _debounce = Timer(changeDelay, () => unawaited(sync()));
  }

  /// Um sync agora. Se já houver um em andamento, outro roda logo depois
  /// (para levar o que mudou no meio). Se trouxer mudanças de outro
  /// aparelho, conta em [SyncState.pulls], exceto com [notify] falso (a
  /// primeira conexão, em que a escolha foi do usuário).
  ///
  /// Enquanto a primeira conexão espera a escolha ([SyncState.firstSync]),
  /// não sincroniza: um gatilho automático (voltar ao app, uma mudança)
  /// enviaria a junção antes de a pessoa escolher (#444). O
  /// [resolveFirstSync] limpa a pergunta antes de chamar este.
  Future<void> sync({
    FirstSync mode = FirstSync.merge,
    bool notify = true,
  }) async {
    if (!state.connected || state.firstSync != null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _debounce?.cancel();
    final connection = _connection;
    bool stale() => connection != _connection;
    state = state.copyWith(phase: SyncPhase.syncing);
    try {
      final engine = SyncEngine(
        client: await _clientFor(),
        target: _LocalTarget(ref),
        device: await deviceId(ref.read(deviceStorageProvider)),
      );
      var current = mode;
      var pulled = false;
      do {
        _again = false;
        // Sem `pulled |= (await ...).pulled`: essa forma quebra o build
        // wasm (o dart2wasm gera um módulo que o wasm-opt não lê).
        final result = await engine.sync(mode: current);
        if (result.pulled) pulled = true;
        current = FirstSync.merge;
      } while (_again && !stale());
      final now = DateTime.now();
      final session = await _store.read();
      // Desconectou no meio: o que veio do Dropbox já está no aparelho, mas
      // a sessão e a tela são da desconexão. Logo antes de gravar, como no
      // [_firstSync].
      if (stale()) return;
      await _store.write(
        SyncSession(
          refreshToken: session.refreshToken,
          account: session.account,
          lastSync: now,
        ),
      );
      // E durante a gravação: a do disconnect vem depois e vale; a tela
      // também fica com ela.
      if (stale()) return;
      state = state.copyWith(
        phase: SyncPhase.idle,
        lastSync: now,
        pulls: pulled && notify ? state.pulls + 1 : null,
      );
    } on Exception catch (error) {
      if (!stale()) _fail(error);
    } finally {
      _running = false;
    }
  }

  /// O pedido do iOS, com o app em segundo plano (#500): um sync, e o
  /// horário dele se deu certo. Desconectado, não há o que fazer (e conta
  /// como falha, para o iOS não insistir).
  Future<bool> syncInBackground() async {
    if (!state.connected) return false;
    await sync();
    if (state.phase != SyncPhase.idle) return false;
    final now = DateTime.now();
    await ref.read(backgroundSyncStorageProvider).write(now.toIso8601String());
    state = state.copyWith(lastBackground: now);
    return true;
  }

  Future<DropboxClient> _clientFor() async => _client ??= DropboxClient(
    ref.read(syncDioProvider),
    appKey: _env.dropboxAppKey!,
    refreshToken: (await _store.read()).refreshToken!,
  );

  void _fail(Exception error) {
    if (error is DropboxAuthException) _client = null;
    state = state.copyWith(
      phase: error is DropboxOfflineException
          ? SyncPhase.offline
          : SyncPhase.error,
      error: _problem(error),
    );
  }

  static Problem _problem(Exception error) => switch (error) {
    DropboxAuthException() => const Problem.dropboxAccessExpired(),
    DropboxOfflineException() => const Problem.dropboxOffline(),
    DataFailure(:final problem) => problem,
    _ => Problem.syncFailed('$error'),
  };
}

/// Os dados do aparelho para o [SyncEngine]: o mesmo caminho do importar,
/// que recarrega as telas.
class _LocalTarget implements SyncTarget {
  _LocalTarget(this._ref);

  final Ref _ref;

  @override
  Map<String, dynamic> currentFile() =>
      _ref.read(localDataProvider)!.currentFile();

  @override
  Future<void> apply(Map<String, dynamic> file, {required bool merge}) => _ref
      .read(localDataActionsProvider)
      .import(file, merge: merge, notify: false);

  @override
  Future<void> markSynced(String device, DateTime at) =>
      _ref.read(localDataProvider)!.markSynced(device, at);
}
