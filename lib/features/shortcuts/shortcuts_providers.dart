import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shortcuts/data/native_shortcuts.dart';
import 'package:ishinydex/features/shortcuts/data/shortcuts_storage.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';

/// O lado nativo: o canal no app do iPhone; fora dele, nenhum.
final nativeShortcutsProvider = Provider<NativeShortcuts>(
  (ref) => nativeShortcutsFor(web: kIsWeb, platform: defaultTargetPlatform),
);

NativeShortcuts nativeShortcutsFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? ChannelNativeShortcuts()
    : const NoNativeShortcuts();

final shortcutsStorageProvider = Provider<ShortcutsStorage>(
  (ref) => const PrefsShortcutsStorage(),
);

/// Ajustes → Atalhos e Siri: o padrão até a escolha guardada chegar.
final shortcutsSettingsProvider =
    NotifierProvider<ShortcutsSettingsNotifier, ShortcutsSettings>(
      ShortcutsSettingsNotifier.new,
    );

class ShortcutsSettingsNotifier extends Notifier<ShortcutsSettings> {
  var _chosen = false;

  @override
  ShortcutsSettings build() {
    unawaited(
      ref.read(shortcutsStorageProvider).read().then((saved) {
        if (!_chosen) state = saved;
      }),
    );
    return defaultShortcutsSettings;
  }

  /// A caçada do +1; `null` = a última usada.
  Future<void> setFixedHunt(int? huntId) =>
      _save((fixedHunt: huntId, vibrate: state.vibrate));

  Future<void> setVibrate({required bool on}) =>
      _save((fixedHunt: state.fixedHunt, vibrate: on));

  Future<void> _save(ShortcutsSettings settings) async {
    _chosen = true;
    state = settings;
    await ref.read(shortcutsStorageProvider).write(settings);
  }
}

/// As caçadas que os Atalhos alcançam: as ativas que contam (as de horas
/// usam o cronômetro, sem +1).
List<ShinyHunt> shortcutHunts(List<ShinyHunt> hunts) => [
  for (final h in hunts)
    if (!h.paused && !h.timed) h,
];

/// O nome da caçada nos Atalhos: o da forma.
String shortcutHuntName(ShinyHunt hunt) =>
    hunt.formRef?.displayName ?? 'Pokémon';

/// A cópia para o lado nativo, com os textos no idioma [l10n]. Para o
/// widget (#485), as odds de cada caçada ([oddsOf], as do cartão) e o
/// jogo ([gameOf]).
ShortcutsSnapshot shortcutsSnapshot({
  required List<ShinyHunt> hunts,
  required ShortcutsSettings settings,
  required int? lastHunt,
  required bool cooldown,
  required AppLocalizations l10n,
  HuntOdds? Function(ShinyHunt hunt)? oddsOf,
  String? Function(ShinyHunt hunt)? gameOf,
  String? Function(ShinyHunt hunt)? methodOf,
}) {
  String? odds(ShinyHunt h) {
    final odds = oddsOf?.call(h);
    if (odds == null) return null;
    final chance = h.chance(odds.rule, hasCharm: odds.hasCharm);
    return chance > 0 ? oddsLabel(chance, l10n.localeName) : null;
  }

  final listed = [
    for (final h in shortcutHunts(hunts))
      (
        id: h.id,
        name: shortcutHuntName(h),
        count: h.count,
        unit: l10n.huntUnit(h.unit),
        sprite: h.formRef?.spriteFor(shiny: true),
        odds: odds(h),
        game: gameOf?.call(h),
        step: h.step,
      ),
  ];
  return ShortcutsSnapshot(
    timer: shortcutTimer(hunts, gameOf: gameOf, methodOf: methodOf),
    locale: l10n.localeName,
    hunts: listed,
    defaultHunt: defaultShortcutHunt(
      listed,
      fixed: settings.fixedHunt,
      last: lastHunt,
    ),
    cooldown: cooldown ? HuntCooldown.duration : Duration.zero,
    vibrate: settings.vibrate,
    texts: (
      counted: l10n.shortcutCounted('{name}', '{count}', '{unit}'),
      noHunt: l10n.shortcutsNoHunt,
      wait: l10n.shortcutWait,
      continueHunt: l10n.shortcutContinue,
      found: l10n.huntFound,
      hunts: l10n.huntsTitle,
      timerSession: l10n.liveActivitySession,
      timerSince: l10n.liveActivitySince,
      stopTimer: l10n.liveActivityStop,
    ),
  );
}

/// O cronômetro da Live Activity (#496): o da caçada ativa por tempo que
/// corre (só um corre por vez; se houver dois, o que começou por último).
ShortcutTimer? shortcutTimer(
  List<ShinyHunt> hunts, {
  String? Function(ShinyHunt hunt)? gameOf,
  String? Function(ShinyHunt hunt)? methodOf,
}) {
  final running = [
    for (final h in hunts)
      if (!h.paused && h.timed && h.runningSince != null) h,
  ]..sort((a, b) => b.runningSince!.compareTo(a.runningSince!));
  final hunt = running.firstOrNull;
  if (hunt == null) return null;
  final session = hunt.runningSince!;
  return (
    id: hunt.id,
    name: shortcutHuntName(hunt),
    sprite: hunt.formRef?.spriteFor(shiny: true),
    subtitle: [?gameOf?.call(hunt), ?methodOf?.call(hunt)].join(' · '),
    since: session.subtract(Duration(seconds: hunt.accumulatedSeconds)),
    session: session,
  );
}

final shortcutsControllerProvider = Provider<ShortcutsController>(
  ShortcutsController.new,
);

/// Aplica o que o lado nativo fez com o app fechado.
class ShortcutsController {
  ShortcutsController(this._ref);

  final Ref _ref;

  /// Os +1 e −1 entram pelo caminho de sempre (odds, cadeia, última
  /// usada); devolve o que abrir. Caçada que não está mais ativa (terminou
  /// noutro aparelho, por exemplo) perde o que foi contado nela.
  Future<ShortcutLaunch?> drain() async {
    final native = _ref.read(nativeShortcutsProvider);
    final pending = await native.take();
    if (pending.deltas.isNotEmpty || pending.taps.isNotEmpty) {
      final actions = _ref.read(shinyHuntActionsProvider);
      // Cada toque no horário dele (#508), relendo a caçada (o anterior a
      // mudou); o que sobra da soma (uma versão anterior anotou só ela)
      // entra agora.
      final rest = {...pending.deltas};
      for (final tap in pending.taps) {
        rest[tap.hunt] = (rest[tap.hunt] ?? 0) - tap.delta;
      }
      final steps = <({int hunt, int delta, DateTime? at})>[
        for (final tap in [
          ...pending.taps,
        ]..sort((a, b) => a.at.compareTo(b.at)))
          (hunt: tap.hunt, delta: tap.delta, at: tap.at),
        for (final MapEntry(:key, :value) in rest.entries)
          (hunt: key, delta: value, at: null),
      ];
      for (final step in steps) {
        if (step.delta == 0) continue;
        final hunts = shortcutHunts(await _ref.read(shinyHuntsProvider.future));
        final hunt = hunts.where((h) => h.id == step.hunt).firstOrNull;
        if (hunt == null) continue;
        try {
          await actions.add(hunt, step.delta, at: step.at);
        } on AppFailure {
          // Não há a quem mostrar: o app pode nem estar na tela.
        }
      }
    }
    // O botão de parar da Live Activity (#496): para no horário do toque,
    // se o cronômetro ainda corre (pode ter parado noutro aparelho).
    for (final stop in pending.stops) {
      final hunt = (await _ref.read(shinyHuntsProvider.future))
          .where((h) => h.id == stop.hunt && h.running)
          .firstOrNull;
      if (hunt == null) continue;
      try {
        await _ref.read(shinyHuntActionsProvider).stopTimer(hunt, at: stop.at);
      } on AppFailure {
        // Como nos +1: não há a quem mostrar.
      }
    }
    return pending.launch;
  }
}
