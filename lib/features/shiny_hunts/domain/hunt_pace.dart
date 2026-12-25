import 'dart:math';

import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';

/// O ritmo da sessão do modo foco (#465): quantos encontros por hora desde
/// o primeiro +1 depois de abrir a tela. Fica só na memória: sair da tela
/// zera.
///
/// O relógio começa no primeiro passo para a frente, com a contagem dele de
/// base. Uma contagem abaixo da base (o −1 depois do começo) ou um salto
/// grande de uma vez (a contagem digitada) não são ritmo: o relógio volta a
/// esperar o próximo +1.
///
/// Pausas (#479): mais de [breakAfter] fora do app ou sem +1 encerram a
/// sessão, e o próximo +1 começa outra; uma saída curta do app só não conta
/// no tempo.
class HuntPace {
  /// O maior passo de uma vez que ainda conta como ritmo: o segurar o +1
  /// grava de uma vez o que andou.
  static const maxStep = 100;

  /// Os passos e o tempo mínimos para o ritmo aparecer.
  static const minSteps = 3;
  static const minElapsed = Duration(seconds: 30);

  /// A pausa (fora do app ou sem +1) que encerra a sessão.
  static const breakAfter = Duration(minutes: 5);

  int? _seen;
  int? _base;
  DateTime? _start;

  /// O último passo para a frente, para medir a pausa até o próximo.
  DateTime? _last;

  /// Quando o app foi para o fundo.
  DateTime? _hiddenAt;

  void _reset() {
    _start = null;
    _base = null;
    _last = null;
  }

  /// O app foi para o fundo em [now] (se avisar duas vezes, vale a
  /// primeira).
  void hide(DateTime now) => _hiddenAt ??= now;

  /// O app voltou em [now]: fora por mais de [breakAfter], a sessão acaba;
  /// menos que isso, o tempo fora sai da conta.
  void resume(DateTime now) {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    final start = _start;
    if (hiddenAt == null || start == null) return;
    final away = now.difference(hiddenAt);
    if (away > breakAfter) return _reset();
    _start = start.add(away);
    _last = _last?.add(away);
  }

  /// Olha a contagem [count] em [now].
  void observe(int count, DateTime now) {
    final seen = _seen;
    _seen = count;
    if (seen == null || count == seen) return;
    final step = count - seen;
    if (step < 0 && count >= (_base ?? count + 1)) return;
    final paused = _last != null && now.difference(_last!) > breakAfter;
    if (step > 0 && step <= maxStep && (_start == null || paused)) {
      _start = now;
      _base = count;
    } else if (step > maxStep || step < 0) {
      _reset();
    }
    if (step > 0 && _start != null) _last = now;
  }

  /// O tempo desde o começo do relógio, ou nulo antes do primeiro +1 e
  /// depois de uma pausa maior que [breakAfter].
  Duration? elapsed(DateTime now) {
    final start = _start;
    final last = _last;
    if (start == null || (last != null && now.difference(last) > breakAfter)) {
      return null;
    }
    return now.difference(start);
  }

  /// Os encontros por hora em [now]; nulo com poucos passos ou pouco tempo.
  double? perHour(DateTime now) {
    final elapsed = this.elapsed(now);
    final steps = (_seen ?? 0) - (_base ?? 0);
    if (elapsed == null || steps < minSteps || elapsed < minElapsed) {
      return null;
    }
    return steps * Duration.millisecondsPerHour / elapsed.inMilliseconds;
  }
}

/// Uma marca das odds (#465): `multiple`× e quantos encontros faltam até
/// ela; nulo quando ela não chega (a chance é zero ou fica longe demais).
typedef OddsMark = ({int multiple, int? steps});

/// As próximas [count] marcas inteiras das odds depois do múltiplo atual da
/// caçada: abaixo de 1×, 1×, 2× e 3×; com 1,4×, 2×, 3× e 4×.
///
/// Cada encontro soma −ln(1 − p) no múltiplo, com a chance daquele
/// momento: nos métodos de cadeia, a cadeia anda (e volta a 0 no limite,
/// como no Sun/Moon), assim como o Search Level que acompanha a contagem.
/// Sem cadeia e sem nada que acompanhe a contagem, a chance não muda, e a
/// conta é direta. Um método de cadeia para de contar em [limit] encontros.
List<OddsMark> nextOddsMarks(
  ShinyHunt hunt,
  OddsRule rule, {
  required bool hasCharm,
  int count = 3,
  int limit = 200000,
}) {
  final current = hunt.multiple(rule, hasCharm: hasCharm);
  if (current.isInfinite) return const [];
  final first = current.floor() + 1;
  final marks = [for (var i = 0; i < count; i++) first + i];
  final follows = [
    for (final m in rule.modifiers)
      if (m.followsCount) m,
  ];
  if (!rule.hasChain && follows.isEmpty) {
    final p = hunt.chance(rule, hasCharm: hasCharm);
    return [
      for (final mark in marks)
        (
          multiple: mark,
          steps: p <= 0
              ? null
              : p >= 1
              ? 1
              : ((mark - current) / -log(1 - p)).ceil(),
        ),
    ];
  }
  final values = {...hunt.modifiers};
  var chain = hunt.chain;
  var multiple = current;
  final found = <OddsMark>[];
  for (var steps = 1; steps <= limit && found.length < count; steps++) {
    final p = rule.chance(
      form: hunt.form,
      hasCharm: hasCharm,
      values: values,
      chain: chain,
    );
    multiple += p >= 1 ? double.infinity : -log(1 - p);
    while (found.length < count && multiple >= marks[found.length]) {
      found.add((multiple: marks[found.length], steps: steps));
    }
    if (rule.hasChain) chain++;
    if (rule.resetAfter case final limit? when chain > limit) chain = 0;
    for (final m in follows) {
      values[m.id] = ((values[m.id] ?? m.min ?? 0) + 1).clamp(
        m.min ?? 0,
        m.max ?? 1 << 30,
      );
    }
  }
  return [
    ...found,
    for (final mark in marks.skip(found.length)) (multiple: mark, steps: null),
  ];
}
