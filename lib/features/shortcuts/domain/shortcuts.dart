/// Os Atalhos do app nativo (#494) e as ações rápidas do ícone (#498).
///
/// O iOS roda as ações dos Atalhos (Siri, Botão de Ação, toque nas costas)
/// sem abrir o app, e aí o Flutter não está rodando. Por isso o lado nativo
/// guarda uma cópia do que precisa (a [ShortcutsSnapshot]) e anota o que
/// fez; o app aplica essas anotações ([PendingShortcuts]) quando abre ou
/// volta para a frente, pelo caminho de sempre (`ShinyHuntActions.add`).
library;

import 'package:flutter/foundation.dart';

/// O que o app abre ao chegar por uma ação rápida do ícone ou pela ação
/// "Abrir a caçada" dos Atalhos.
@immutable
sealed class ShortcutLaunch {
  const ShortcutLaunch();

  /// A anotação do lado nativo: `hunts`, `focus:<id>`, `found:<id>` ou
  /// `form:<id>` (um resultado do Spotlight, #501).
  /// Outra coisa, nada.
  static ShortcutLaunch? parse(String? raw) {
    final [kind, ...rest] = (raw ?? '').split(':');
    final id = rest.length == 1 ? int.tryParse(rest.single) : null;
    return switch ((kind, id)) {
      ('hunts', null) when rest.isEmpty => const OpenHunts(),
      ('focus', final int id) => OpenHuntFocus(id),
      ('found', final int id) => OpenHuntFound(id),
      ('form', final int id) => OpenForm(id),
      _ => null,
    };
  }
}

/// A lista de caçadas (aba Ativas).
final class OpenHunts extends ShortcutLaunch {
  const OpenHunts();

  @override
  bool operator ==(Object other) => other is OpenHunts;

  @override
  int get hashCode => 0;
}

/// O modo foco da caçada [huntId].
final class OpenHuntFocus extends ShortcutLaunch {
  const OpenHuntFocus(this.huntId);

  final int huntId;

  @override
  bool operator ==(Object other) =>
      other is OpenHuntFocus && other.huntId == huntId;

  @override
  int get hashCode => huntId;
}

/// A forma [formId], tocada na busca do iPhone (#501): a caçada ativa
/// dela no modo foco, se houver; senão, a forma no Pokédex.
final class OpenForm extends ShortcutLaunch {
  const OpenForm(this.formId);

  final int formId;

  @override
  bool operator ==(Object other) => other is OpenForm && other.formId == formId;

  @override
  int get hashCode => formId;
}

/// O "Encontrei!" da caçada [huntId].
final class OpenHuntFound extends ShortcutLaunch {
  const OpenHuntFound(this.huntId);

  final int huntId;

  @override
  bool operator ==(Object other) =>
      other is OpenHuntFound && other.huntId == huntId;

  @override
  int get hashCode => -huntId;
}

/// O que o lado nativo fez com o app fechado: os +1 e −1 por caçada
/// (`deltas`, id → soma) e o que abrir (`launch`).
typedef PendingShortcuts = ({
  Map<int, int> deltas,
  ShortcutLaunch? launch,

  /// Cada toque, com o horário (#508); a soma deles também está em
  /// [deltas]. O que sobra em [deltas] (anotado por uma versão anterior)
  /// entra sem horário.
  List<ShortcutTap> taps,

  /// O cronômetro parado pela Live Activity (#496), com o horário.
  List<TimerStop> stops,
});

/// O botão de parar da Live Activity (#496): a caçada e quando.
typedef TimerStop = ({int hunt, DateTime at});

/// O cronômetro que corre, para a Live Activity (#496): a caçada por tempo,
/// o começo da contagem (o agora menos o tempo somado antes, para o iOS
/// contar o total sozinho) e o começo desta sessão. `subtitle` é o jogo e
/// o método, como no cartão.
typedef ShortcutTimer = ({
  int id,
  String name,
  String? sprite,
  String subtitle,
  DateTime since,
  DateTime session,
});

/// Um toque dos Atalhos ou do widget (#508).
typedef ShortcutTap = ({int hunt, DateTime at, int delta});

/// A escolha de Ajustes → Atalhos e Siri: a caçada do +1 (`fixedHunt`
/// `null` = a última usada) e a vibração.
typedef ShortcutsSettings = ({int? fixedHunt, bool vibrate});

const ShortcutsSettings defaultShortcutsSettings = (
  fixedHunt: null,
  vibrate: true,
);

/// Uma caçada como o lado nativo vê: nome, contagem e a unidade já
/// traduzida. Para o widget (#485): o endereço do sprite shiny, as odds
/// (`1/274`) e o jogo, que aparece ao escolher a caçada do widget.
typedef ShortcutHunt = ({
  int id,
  String name,
  int count,
  String unit,
  String? sprite,
  String? odds,
  String? game,

  /// O passo do +1 (#509): o +1 do widget e dos Atalhos soma ele.
  int step,
});

/// Os textos que o lado nativo mostra, já no idioma do app. `{name}`,
/// `{count}` e `{unit}` são trocados lá.
typedef ShortcutTexts = ({
  String counted,
  String noHunt,
  String wait,
  String continueHunt,
  String found,
  String hunts,

  /// Os da Live Activity (#496): "nesta sessão", "desde" e o rótulo do
  /// botão de parar.
  String timerSession,
  String timerSince,
  String stopTimer,
});

/// Tudo o que o lado nativo precisa para agir sem o app aberto.
class ShortcutsSnapshot {
  const ShortcutsSnapshot({
    required this.locale,
    required this.hunts,
    required this.defaultHunt,
    required this.cooldown,
    required this.vibrate,
    required this.texts,
    this.timer,
  });

  /// O idioma do app (`pt_BR`), para o número sair no formato dele.
  final String locale;

  /// As caçadas ativas que contam encontros (as de horas ficam de fora).
  final List<ShortcutHunt> hunts;

  /// A que recebe o +1 quando a ação não diz qual.
  final int? defaultHunt;

  /// O intervalo no +1 (#473); zero = desligado.
  final Duration cooldown;

  final bool vibrate;

  final ShortcutTexts texts;

  /// O cronômetro que corre, se há (#496).
  final ShortcutTimer? timer;

  Map<String, Object?> toJson() => {
    'locale': locale,
    'defaultHunt': defaultHunt,
    'cooldownMs': cooldown.inMilliseconds,
    'vibrate': vibrate,
    'hunts': [
      for (final h in hunts)
        {
          'id': h.id,
          'name': h.name,
          'count': h.count,
          'unit': h.unit,
          'sprite': h.sprite,
          'odds': h.odds,
          'game': h.game,
          'step': h.step,
        },
    ],
    'texts': {
      'counted': texts.counted,
      'noHunt': texts.noHunt,
      'wait': texts.wait,
      'continue': texts.continueHunt,
      'found': texts.found,
      'hunts': texts.hunts,
      'timerSession': texts.timerSession,
      'timerSince': texts.timerSince,
      'stopTimer': texts.stopTimer,
    },
    'timer': switch (timer) {
      final t? => {
        'id': t.id,
        'name': t.name,
        'sprite': t.sprite,
        'subtitle': t.subtitle,
        'since': t.since.millisecondsSinceEpoch / 1000,
        'session': t.session.millisecondsSinceEpoch / 1000,
      },
      null => null,
    },
  };
}

/// A caçada que recebe o +1: a escolhida em Ajustes, se ainda está ativa;
/// senão a última usada, se está; senão a primeira ativa.
int? defaultShortcutHunt(
  List<ShortcutHunt> hunts, {
  required int? fixed,
  required int? last,
}) {
  bool active(int? id) => id != null && hunts.any((h) => h.id == id);
  if (active(fixed)) return fixed;
  if (active(last)) return last;
  return hunts.firstOrNull?.id;
}
