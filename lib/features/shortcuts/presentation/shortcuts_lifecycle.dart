import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/form_sheet.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_card.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/shortcuts/shortcuts_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Liga os Atalhos (#494) e as ações rápidas (#498) à vida do app: ao
/// abrir, ao voltar para a frente e quando o lado nativo avisa, aplica o
/// que ele fez e abre o que foi pedido; e mantém a cópia dele em dia com
/// as caçadas, a escolha de Ajustes e o idioma. Fora do app do iPhone, não
/// faz nada.
class ShortcutsLifecycle extends ConsumerStatefulWidget {
  const ShortcutsLifecycle({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<ShortcutsLifecycle> createState() => _ShortcutsLifecycleState();
}

class _ShortcutsLifecycleState extends ConsumerState<ShortcutsLifecycle> {
  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _changes;
  String? _published;

  /// Um de cada vez: o aviso do lado nativo e a volta ao app chegam juntos.
  Future<void> _draining = Future.value();

  @override
  void initState() {
    super.initState();
    final native = ref.read(nativeShortcutsProvider);
    if (!native.available) return;
    _changes = native.changes.listen((_) => _drain());
    _lifecycle = AppLifecycleListener(onResume: _drain);
    _drain();
  }

  void _drain() => _draining = _draining.then((_) async {
    final launch = await ref.read(shortcutsControllerProvider).drain();
    if (launch != null && mounted) await _open(launch);
  });

  Future<void> _open(ShortcutLaunch launch) async {
    final router = ref.read(routerProvider);
    final matches = switch (launch) {
      OpenHuntFocus(:final huntId) ||
      OpenHuntFound(:final huntId) => (ShinyHunt h) => h.id == huntId,
      OpenForm(:final formId) => (ShinyHunt h) => h.form == formId,
      OpenHunts() => null,
    };
    // Qualquer caçada ativa: a Live Activity (#496) abre as por tempo.
    final hunt = matches == null
        ? null
        : (await ref.read(shinyHuntsProvider.future))
              .where((h) => !h.paused && matches(h))
              .firstOrNull;
    // Uma forma sem caçada ativa (o Spotlight, #501): a espécie no
    // Pokédex, com a ficha da forma por cima.
    if (launch case OpenForm(:final formId) when hunt == null) {
      final catalog = ref.read(catalogLoadProvider)?.catalog;
      final species = catalog?.pokedexSpecies
          .where((s) => s.forms.contains(formId))
          .firstOrNull;
      if (species == null) return;
      router.go(Routes.pokedexSpecies(species.name));
      await WidgetsBinding.instance.endOfFrame;
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      unawaited(showFormSheet(context, catalog!.formRef(formId)));
      return;
    }
    router.go(Routes.hunts(active: true));
    // A lista chega primeiro: o foco e o cadastro abrem por cima dela.
    await WidgetsBinding.instance.endOfFrame;
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (hunt == null || context == null || !context.mounted) return;
    unawaited(
      launch is OpenHuntFound
          ? finishHunt(context, hunt)
          : openHuntFocus(context, hunt),
    );
  }

  void _publish(ShortcutsSnapshot snapshot) {
    final json = jsonEncode(snapshot.toJson());
    if (json == _published) return;
    _published = json;
    unawaited(ref.read(nativeShortcutsProvider).publish(snapshot));
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    unawaited(_changes?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_lifecycle != null) {
      final hunts = ref.watch(shinyHuntsProvider).value;
      final saves = ref.watch(savesProvider).value ?? const <Save>[];
      final methods = ref.watch(shinyMethodsProvider)(null);
      if (hunts != null) {
        _publish(
          shortcutsSnapshot(
            hunts: hunts,
            settings: ref.watch(shortcutsSettingsProvider),
            lastHunt: ref.watch(lastHuntProvider),
            cooldown: ref.watch(huntCooldownProvider),
            l10n: context.l10n,
            oddsOf: ref.watch(huntOddsProvider),
            gameOf: (hunt) =>
                saves.where((s) => s.id == hunt.save).firstOrNull?.game,
            methodOf: (hunt) =>
                switch (methods.where((m) => m.id == hunt.method).firstOrNull) {
                  final m? => context.catalogText(m.label, m.labels),
                  null => null,
                },
          ),
        );
      }
    }
    return widget.child;
  }
}
