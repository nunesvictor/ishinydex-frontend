import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/utils/origin_mark.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:ishinydex/core/widgets/confirm_dialog.dart';
import 'package:ishinydex/core/widgets/origin_mark_chip.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/core/widgets/progress_badge.dart';
import 'package:ishinydex/core/widgets/remote_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';

void main() {
  group('PokemonSprite', () {
    testWidgets('sem url mostra o placeholder', (tester) async {
      await pumpWidgetApp(tester, const PokemonSprite(url: null));
      expect(find.byIcon(Icons.catching_pokemon), findsOneWidget);
    });

    testWidgets('imagem com erro cai no placeholder', (tester) async {
      await pumpWidgetApp(
        tester,
        const PokemonSprite(url: 'http://x/1.png', semanticLabel: 'bulba'),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.catching_pokemon), findsOneWidget);
    });

    testWidgets('enquanto carrega, mostra o placeholder (#434)', (
      tester,
    ) async {
      final previous = RemoteImageCache.instance;
      addTearDown(() => RemoteImageCache.instance = previous);
      final pending = Completer<Uint8List>();
      RemoteImageCache.instance = RemoteImageCache(
        directory: () async => throw const FileSystemException('sem disco'),
        download: (_) => pending.future,
      );
      await pumpWidgetApp(
        tester,
        const PokemonSprite(url: 'http://x/carregando.png'),
      );
      await tester.pump();
      expect(find.byIcon(Icons.catching_pokemon), findsOneWidget);
    });

    testWidgets('falhou: tenta de novo quando o app volta (#438)', (
      tester,
    ) async {
      final previous = RemoteImageCache.instance;
      addTearDown(() => RemoteImageCache.instance = previous);
      var online = false;
      var downloads = 0;
      RemoteImageCache.instance = RemoteImageCache(
        directory: () async => throw const FileSystemException('sem disco'),
        download: (_) async {
          downloads++;
          if (!online) throw const SocketException('modo avião');
          return _png;
        },
      );
      await pumpWidgetApp(
        tester,
        const PokemonSprite(url: 'http://x/volta.png'),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.byIcon(Icons.catching_pokemon), findsOneWidget);
      expect(downloads, 1);

      // Ainda sem rede: falha de novo e continua esperando a próxima volta.
      await _resume(tester);
      expect(downloads, 2);
      expect(find.byIcon(Icons.catching_pokemon), findsOneWidget);

      online = true;
      await _resume(tester);
      expect(downloads, 3);
      expect(find.byIcon(Icons.catching_pokemon), findsNothing);
      expect(find.byType(RawImage), findsOneWidget);

      // Carregado: voltar ao app não baixa de novo.
      await _resume(tester);
      expect(downloads, 3);
    });

    testWidgets(
      'placeholder na cor outline, visível na casa registrada (#436)',
      (tester) async {
        await pumpWidgetApp(tester, const PokemonSprite(url: null));
        final context = tester.element(find.byType(PokemonSprite));
        final icon = tester.widget<Icon>(find.byIcon(Icons.catching_pokemon));
        expect(icon.color, Theme.of(context).colorScheme.outline);
      },
    );
  });

  group('marca de origem', () {
    testWidgets('chip com ícone, nome e tooltip', (tester) async {
      await pumpWidgetApp(
        tester,
        const Scaffold(body: OriginMarkChip(OriginMark.paldea)),
      );

      // Sigla no chip; nome dos jogos no tooltip.
      expect(find.text('SV'), findsOneWidget);
      expect(
        find.byTooltip('Marca de origem: Scarlet e Violet'),
        findsOneWidget,
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, OriginMark.paldea.asset);
      // Glifo branco pintado com a cor do tema.
      expect(image.color, isNotNull);
      expect(image.colorBlendMode, BlendMode.srcIn);
    });

    testWidgets('ícone usa a cor do IconTheme ao redor', (tester) async {
      await pumpWidgetApp(
        tester,
        const IconTheme(
          data: IconThemeData(color: Colors.pink),
          child: OriginMarkIcon(OriginMark.go, size: 18),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));

      expect(image.width, 18);
      expect(image.color, Colors.pink);
      expect(find.bySemanticsLabel('Pokémon GO'), findsOneWidget);
    });
  });

  testWidgets('ProgressBadge mostra contagem e percentual', (tester) async {
    await pumpWidgetApp(
      tester,
      const Column(
        children: [
          ProgressBadge(registered: 1, total: 3),
          ProgressBadge(registered: 3, total: 3),
          ProgressBadge(registered: 0, total: 0),
        ],
      ),
    );
    expect(find.text('1/3 (33%)'), findsOneWidget);
    expect(find.text('3/3 (100%)'), findsOneWidget);
    expect(find.text('0/0 (0%)'), findsOneWidget);
  });

  testWidgets('views de estado', (tester) async {
    var retried = false;
    await pumpWidgetApp(
      tester,
      Column(
        children: [
          const SizedBox(height: 50, child: LoadingView()),
          ErrorView(error: 'falhou', onRetry: () => retried = true),
          const ErrorView(error: 'sem retry'),
          const EmptyView(message: 'vazio'),
        ],
      ),
    );
    expect(find.text('falhou'), findsOneWidget);
    expect(find.text('vazio'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    expect(retried, true);
  });

  group('showConfirmDialog', () {
    Future<bool?> open(WidgetTester tester, TargetPlatform platform) async {
      bool? result;
      await pumpWidgetApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showConfirmDialog(
              context,
              title: 'Título',
              message: 'Mensagem',
              destructive: true,
              icon: Icons.warning_amber_rounded,
            ),
            child: const Text('abrir'),
          ),
        ),
        platform: platform,
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Mensagem'), findsOneWidget);
      return result;
    }

    testWidgets('confirmar (Material)', (tester) async {
      await open(tester, TargetPlatform.android);
      expect(find.byType(TextButton), findsWidgets);
      // Destrutivo: confirmação na cor de erro e ícone de alerta.
      final context = tester.element(find.text('Confirmar'));
      expect(
        DefaultTextStyle.of(context).style.color,
        Theme.of(context).colorScheme.error,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Mensagem'), findsNothing);
    });

    testWidgets('cancelar (Cupertino) retorna false', (tester) async {
      bool? result;
      await setScreenSize(tester, compactSize);
      await pumpWidgetApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showConfirmDialog(
              context,
              title: 'T',
              message: 'M',
            ),
            child: const Text('abrir'),
          ),
        ),
        platform: TargetPlatform.iOS,
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDialogAction), findsNWidgets(2));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(result, false);
    });

    testWidgets('fechar sem escolher retorna false', (tester) async {
      bool? result;
      await pumpWidgetApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showConfirmDialog(
              context,
              title: 'T',
              message: 'M',
            ),
            child: const Text('abrir'),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(result, false);
    });
  });
}

/// Um PNG de 1×1 transparente.
final _png = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  ),
);

/// O app sai e volta ao primeiro plano (o `onResume`), e a imagem carrega.
Future<void> _resume(WidgetTester tester) async {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
  await tester.pump();
  // A leitura e a decodificação são assíncronas de verdade.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}
