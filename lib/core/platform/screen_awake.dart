import 'package:wakelock_plus/wakelock_plus.dart';

/// A tela acesa do modo foco (#465), pelo `wakelock_plus`: no app nativo,
/// o iOS não apaga a tela; no PWA, o navegador usa a Screen Wake Lock API
/// (ou um vídeo mudo, onde ela não existe).

/// Pede a tela acesa; verdadeiro se o aparelho atendeu. Sem o plugin (os
/// testes) ou com o pedido recusado, falso, e a tela segue apagando.
Future<bool> keepScreenOn() async {
  try {
    await WakelockPlus.enable();
    return await WakelockPlus.enabled;
  } on Object {
    return false;
  }
}

/// Devolve a tela ao normal: ela volta a apagar.
Future<void> releaseScreen() async {
  try {
    await WakelockPlus.disable();
  } on Object {
    // Sem o plugin, não havia o que devolver.
  }
}
