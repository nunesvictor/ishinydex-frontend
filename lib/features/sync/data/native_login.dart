import 'package:flutter/services.dart';

/// A janela de login do iOS (`ASWebAuthenticationSession`, #421): abre a
/// URL numa janela por cima do app e fecha quando a página navega para o
/// esquema do app, entregando esse endereço. O login do Dropbox volta
/// assim, pela página de ponte do Pages (`site/dropbox/` do repositório
/// principal), sem copiar e colar.
abstract interface class NativeLogin {
  /// Só o app do iPhone tem a janela.
  bool get available;

  /// Abre [url] e espera a volta para [scheme]. `null`: a pessoa fechou a
  /// janela.
  Future<Uri?> authenticate(Uri url, {required String scheme});
}

/// Sem a janela (a web, os testes).
class NoNativeLogin implements NativeLogin {
  const NoNativeLogin();

  @override
  bool get available => false;

  @override
  Future<Uri?> authenticate(Uri url, {required String scheme}) async => null;
}

/// Pelo canal `ishinydex/login` (`LoginBridge.swift`).
class ChannelNativeLogin implements NativeLogin {
  const ChannelNativeLogin([
    this._channel = const MethodChannel('ishinydex/login'),
  ]);

  final MethodChannel _channel;

  @override
  bool get available => true;

  @override
  Future<Uri?> authenticate(Uri url, {required String scheme}) async {
    final back = await _channel.invokeMethod<String>('authenticate', {
      'url': url.toString(),
      'scheme': scheme,
    });
    return back == null ? null : Uri.parse(back);
  }
}

NativeLogin nativeLoginFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? const ChannelNativeLogin()
    : const NoNativeLogin();
