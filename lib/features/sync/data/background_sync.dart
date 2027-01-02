import 'package:flutter/services.dart';

/// O sync em segundo plano (#500): de vez em quando, o iOS acorda o app
/// (uma `BGAppRefreshTask`, em `BackgroundSyncBridge.swift`) para ele
/// sincronizar com o Dropbox sem ser aberto. O iOS decide quando: pode
/// demorar horas, ou não acontecer se o app for pouco usado.
abstract interface class BackgroundSync {
  /// Só o app do iPhone tem; na web, não há tarefa em segundo plano.
  bool get available;

  /// Passa a atender os pedidos do iOS: [run] sincroniza e diz se deu
  /// certo. Avisa o lado nativo de que o Dart está pronto (um pedido que
  /// chegou antes, com o app abrindo, roda agora).
  Future<void> listen(Future<bool> Function() run);
}

/// Sem lado nativo (a web, os testes): nada a fazer.
class NoBackgroundSync implements BackgroundSync {
  const NoBackgroundSync();

  @override
  bool get available => false;

  @override
  Future<void> listen(Future<bool> Function() run) async {}
}

/// Pelo canal `ishinydex/background_sync`.
class ChannelBackgroundSync implements BackgroundSync {
  const ChannelBackgroundSync([
    this._channel = const MethodChannel('ishinydex/background_sync'),
  ]);

  final MethodChannel _channel;

  @override
  bool get available => true;

  @override
  Future<void> listen(Future<bool> Function() run) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sync') return await run();
      throw MissingPluginException(call.method);
    });
    await _channel.invokeMethod<void>('ready');
  }
}

/// O do app do iPhone; nos outros, nenhum.
BackgroundSync backgroundSyncFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? const ChannelBackgroundSync()
    : const NoBackgroundSync();
