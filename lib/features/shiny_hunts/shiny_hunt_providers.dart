import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:ishinydex/core/clock.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/data/hunt_cooldown_storage.dart';
import 'package:ishinydex/features/shiny_hunts/data/last_hunt_storage.dart';
import 'package:ishinydex/features/shiny_hunts/data/sprite_source.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_log.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_hunt_repository.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/domain/sprite_diff.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';

export 'package:ishinydex/core/clock.dart';

final shinyHuntRepositoryProvider = Provider<ShinyHuntRepository>(
  (ref) => ref.watch(fakeBackendProvider),
);

/// As caçadas em andamento e pausadas.
final FutureProvider<List<ShinyHunt>> shinyHuntsProvider =
    FutureProvider.autoDispose<List<ShinyHunt>>(
      (ref) => ref.watch(shinyHuntRepositoryProvider).fetchShinyHunts(),
    );

/// Formas com caçada em andamento (não pausada): o selo no slot da box. A
/// caçada de uma pré-evolução vale também para o objetivo (#315).
final Provider<Set<int>> huntedFormsProvider = Provider.autoDispose<Set<int>>(
  (ref) => {
    for (final h in ref.watch(shinyHuntsProvider).value ?? const <ShinyHunt>[])
      if (!h.paused) ...[h.form, ?h.goal],
  },
);

/// As odds de uma caçada (#221): a regra do método no jogo do save e se o
/// save tem o Shiny Charm. `null` sem save, sem método ou sem regra no
/// catálogo (catálogo antigo).
typedef HuntOdds = ({OddsRule rule, bool hasCharm});

/// A regra de odds do método no jogo do save.
final oddsRuleProvider =
    Provider<OddsRule? Function(String? method, Save? save)>((ref) {
      final catalog = ref.watch(fakeBackendProvider).catalog;
      return (method, save) => catalog?.oddsRule(method, save?.trainer.version);
    });

final Provider<HuntOdds? Function(ShinyHunt)> huntOddsProvider =
    Provider.autoDispose<HuntOdds? Function(ShinyHunt)>((ref) {
      final saves = ref.watch(savesProvider).value ?? const <Save>[];
      final ruleFor = ref.watch(oddsRuleProvider);
      return (hunt) {
        final save = saves.where((s) => s.id == hunt.save).firstOrNull;
        if (save == null) return null;
        final rule = ruleFor(hunt.method, save);
        return rule == null ? null : (rule: rule, hasCharm: save.hasShinyCharm);
      };
    });

/// A última caçada retomada e quando (#279). A tela de Caçadas vai para a
/// aba Ativas, com o cartão dela no topo e um destaque breve; o instante
/// distingue retomar a mesma caçada duas vezes.
typedef ResumedHunt = ({int id, DateTime at});

final resumedHuntProvider = NotifierProvider<ResumedHuntNotifier, ResumedHunt?>(
  ResumedHuntNotifier.new,
);

class ResumedHuntNotifier extends Notifier<ResumedHunt?> {
  @override
  ResumedHunt? build() => null;

  void mark(int id, DateTime at) => state = (id: id, at: at);
}

final shinyHuntActionsProvider = Provider<ShinyHuntActions>(
  ShinyHuntActions.new,
);

/// O que se faz com uma caçada; cada ação grava e recarrega a lista. Falhas
/// (`AppFailure`) sobem para a tela mostrar.
class ShinyHuntActions {
  ShinyHuntActions(this._ref);

  final Ref _ref;

  DateTime get _now => _ref.read(clockProvider)();

  DateTime get _today {
    final now = _now;
    return DateTime(now.year, now.month, now.day);
  }

  /// Grava; o que andou entra no registro das sessões (#508) no horário
  /// [at], ou agora.
  Future<ShinyHunt> save(ShinyHunt hunt, {DateTime? at}) async {
    final saved = await _ref
        .read(shinyHuntRepositoryProvider)
        .saveShinyHunt(hunt, at: at ?? _now);
    _ref.invalidate(shinyHuntsProvider);
    return saved;
  }

  HuntOdds? _odds(ShinyHunt hunt) => _ref.read(huntOddsProvider)(hunt);

  /// +1/−1 (ou o que andou segurando): com odds, cada encontro entra na
  /// chance acumulada e na cadeia. A caçada vira a última usada (#494). O
  /// toque dos Atalhos traz o horário dele ([at], #508).
  Future<ShinyHunt> add(ShinyHunt hunt, int delta, {DateTime? at}) {
    _ref.read(lastHuntProvider.notifier).mark(hunt.id);
    return save(at: at, switch (_odds(hunt)) {
      (:final rule, :final hasCharm) => hunt.advanced(
        rule,
        delta,
        hasCharm: hasCharm,
      ),
      null => hunt.copyWith(count: max(0, hunt.count + delta)),
    });
  }

  /// A contagem digitada.
  Future<ShinyHunt> setCount(ShinyHunt hunt, int count) =>
      save(switch (_odds(hunt)) {
        (:final rule, :final hasCharm) => hunt.withCount(
          rule,
          count,
          hasCharm: hasCharm,
        ),
        null => hunt.copyWith(count: count),
      });

  /// "Quebrou": a cadeia volta a 0.
  Future<ShinyHunt> breakChain(ShinyHunt hunt) => save(hunt.broken());

  /// Inicia ou para o cronômetro.
  Future<ShinyHunt> toggleTimer(ShinyHunt hunt) => save(
    hunt.running ? hunt.stopped(_now) : hunt.copyWith(runningSince: _now),
  );

  /// Para o cronômetro em [at] (o botão da Live Activity, #496); sem ele,
  /// agora. Um horário antes do começo vale como o começo.
  Future<ShinyHunt> stopTimer(ShinyHunt hunt, {DateTime? at}) {
    final since = hunt.runningSince;
    var when = at ?? _now;
    if (since != null && when.isBefore(since)) when = since;
    return save(hunt.stopped(when), at: when);
  }

  /// Pausar: vai para Pausadas, com o cronômetro parado.
  Future<ShinyHunt> pause(ShinyHunt hunt) =>
      save(hunt.stopped(_now).copyWith(paused: true, pausedAt: _today));

  /// Retomar: volta para Ativas, e a tela vai atrás dela (#279).
  Future<ShinyHunt> resume(ShinyHunt hunt) async {
    final saved = await save(hunt.copyWith(paused: false, pausedAt: null));
    _ref.read(resumedHuntProvider.notifier).mark(saved.id, _now);
    return saved;
  }

  Future<void> delete(int huntId) async {
    await _ref.read(shinyHuntRepositoryProvider).deleteShinyHunt(huntId);
    _ref.invalidate(shinyHuntsProvider);
  }

  /// Hoje, para a data de início de uma caçada nova.
  DateTime today() => _today;

  DateTime now() => _now;
}

/// O `Dio` dos sprites da comparação (#381).
final spriteDioProvider = Provider<Dio>((ref) => Dio());

/// Os pixels de um sprite, pela URL.
final spritePixelsProvider =
    Provider<Future<SpritePixels> Function(String url)>(
      (ref) => SpriteSource(ref.watch(spriteDioProvider)).pixels,
    );

/// A diferença entre o sprite normal e o shiny da forma (#381).
final FutureProviderFamily<SpriteDiff, FormRef> spriteDiffProvider =
    FutureProvider.autoDispose.family<SpriteDiff, FormRef>((ref, form) async {
      final load = ref.watch(spritePixelsProvider);
      final (normal, shiny) = await (
        load(form.spriteUrl),
        load(form.shinySpriteUrl),
      ).wait;
      return SpriteDiff.of(normal, shiny);
    });

final huntCooldownStorageProvider = Provider<HuntCooldownStorage>(
  (ref) => const PrefsHuntCooldownStorage(),
);

/// O intervalo no +1 do modo foco (#473): desligado até a escolha guardada
/// chegar. Ligado, o +1 fica bloqueado por [HuntCooldown.duration] depois
/// de cada toque.
final huntCooldownProvider = NotifierProvider<HuntCooldown, bool>(
  HuntCooldown.new,
);

class HuntCooldown extends Notifier<bool> {
  /// Fixo (decisão do usuário, 2026-12-25).
  static const duration = Duration(milliseconds: 500);

  var _chosen = false;

  @override
  bool build() {
    unawaited(
      ref.read(huntCooldownStorageProvider).read().then((on) {
        if (!_chosen) state = on;
      }),
    );
    return false;
  }

  Future<void> toggle() async {
    _chosen = true;
    state = !state;
    await ref.read(huntCooldownStorageProvider).write(on: state);
  }
}

final lastHuntStorageProvider = Provider<LastHuntStorage>(
  (ref) => const PrefsLastHuntStorage(),
);

/// A última caçada usada neste aparelho (#494): a do último +1 ou −1, ou a
/// última aberta no modo foco. É ela que recebe o +1 dos Atalhos, e a ação
/// rápida "Continuar caçada" abre. `null` até a guardada chegar, ou nunca
/// usada.
final lastHuntProvider = NotifierProvider<LastHunt, int?>(LastHunt.new);

class LastHunt extends Notifier<int?> {
  var _marked = false;

  @override
  int? build() {
    unawaited(
      ref.read(lastHuntStorageProvider).read().then((id) {
        if (!_marked) state = id;
      }),
    );
    return null;
  }

  void mark(int huntId) {
    _marked = true;
    if (state == huntId) return;
    state = huntId;
    unawaited(ref.read(lastHuntStorageProvider).write(huntId));
  }
}

/// O resumo das sessões da caçada (#508), refeito a cada gravação (a lista
/// recarrega).
final ProviderFamily<HuntStats, int> huntStatsProvider = Provider.autoDispose
    .family<HuntStats, int>((ref, huntId) {
      ref.watch(shinyHuntsProvider);
      return HuntStats.of(
        ref.watch(shinyHuntRepositoryProvider).huntEvents(huntId),
        now: ref.read(clockProvider)(),
      );
    });
