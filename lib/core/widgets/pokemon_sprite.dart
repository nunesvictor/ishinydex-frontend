import 'package:ishinydex/core/widgets/remote_image.dart';
import 'package:material_ui/material_ui.dart';

/// A imagem de um sprite remoto, a mesma que o [PokemonSprite] desenha.
///
/// O `imageCache` do Flutter guarda cada imagem pela chave do provider, então
/// quem pré-carrega um sprite (ex.: `NeighborBoxPrecache`) precisa usar
/// exatamente este provider para o [PokemonSprite] encontrá-lo já
/// decodificado. No app nativo, ele também fica guardado em disco
/// ([remoteImage], #425).
ImageProvider spriteImage(String url) => remoteImage(url);

/// Sprite remoto com a Pokébola no lugar enquanto carrega, ou quando a
/// imagem não existe ou falha.
///
/// Um sprite que falhou (sem internet) tenta de novo quando o app volta ao
/// primeiro plano (#438): ex.: desligar o modo avião na Central de Controle
/// e voltar. Sem isso, a box aberta ficava com as Pokébolas até trocar de box.
class PokemonSprite extends StatefulWidget {
  const PokemonSprite({
    required this.url,
    this.size = 64,
    this.semanticLabel,
    super.key,
  });

  final String? url;
  final double size;
  final String? semanticLabel;

  @override
  State<PokemonSprite> createState() => _PokemonSpriteState();
}

class _PokemonSpriteState extends State<PokemonSprite> {
  /// Sobe a cada nova tentativa. Vira a `key` do [Image]: com uma chave
  /// nova, o Flutter cria outro `Image` (outro `State`), que pede a imagem de
  /// novo. A falha já saiu do `imageCache` (#434), então o pedido vai à rede.
  int _attempt = 0;

  void _retry() {
    if (mounted) setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final placeholder = Icon(
      Icons.catching_pokemon,
      size: size * 0.6,
      // `outline`, e não `outlineVariant`: este é quase igual ao fundo da
      // casa registrada (`surfaceContainerHighest`), e a Pokébola sumia
      // (#436).
      color: Theme.of(context).colorScheme.outline,
      semanticLabel: widget.semanticLabel,
    );
    final src = widget.url;
    return SizedBox.square(
      dimension: size,
      child: src == null
          ? placeholder
          : Image(
              key: ValueKey(_attempt),
              image: spriteImage(src),
              width: size,
              height: size,
              fit: BoxFit.contain,
              semanticLabel: widget.semanticLabel,
              // A Pokébola também enquanto carrega (#434): o quadrado não
              // fica vazio. Sprite já na memória chega no primeiro quadro,
              // sem piscar.
              frameBuilder: (_, child, frame, _) =>
                  frame == null ? placeholder : child,
              // Só o sprite que falhou escuta a volta ao primeiro plano.
              errorBuilder: (_, _, _) =>
                  _RetryOnResume(onResume: _retry, child: placeholder),
            ),
    );
  }
}

/// Mostra [child] e chama [onResume] quando o app volta ao primeiro plano.
///
/// O `AppLifecycleListener` é o mesmo aviso que o sync usa (`SyncLifecycle`).
/// Ele vive só enquanto este widget está na tela: um sprite que carregou não
/// tem nenhum.
class _RetryOnResume extends StatefulWidget {
  const _RetryOnResume({required this.onResume, required this.child});

  final VoidCallback onResume;
  final Widget child;

  @override
  State<_RetryOnResume> createState() => _RetryOnResumeState();
}

class _RetryOnResumeState extends State<_RetryOnResume> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: () => widget.onResume());
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
