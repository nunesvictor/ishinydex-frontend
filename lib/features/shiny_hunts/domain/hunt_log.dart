/// O registro das sessões de uma caçada aberta (#508): cada +1, −1, contagem
/// digitada e cada início e parada do cronômetro, com o horário. No fim
/// ("Encontrei!"), vira o resumo do espécime ([HuntStats]) e é apagado.
library;

import 'dart:math';

/// O que aconteceu: a contagem mudou (o valor é o quanto), ou o cronômetro
/// começou ou parou.
enum HuntLogKind { count, start, stop }

/// Uma ação, no horário do aparelho.
typedef HuntEvent = ({DateTime at, int value, HuntLogKind kind});

/// O dia (à meia-noite local) de [at].
DateTime huntDay(DateTime at) => DateTime(at.year, at.month, at.day);

/// Uma sessão: um bloco de toques sem pausa maior que [HuntStats.gap], ou
/// um trecho do cronômetro.
typedef HuntSession = ({DateTime start, Duration active, int count});

/// O resumo das sessões de uma caçada.
class HuntStats {
  const HuntStats({
    required this.active,
    required this.sessions,
    required this.perDay,
    required this.daySessions,
    this.current,
  });

  /// O resumo das [events] até [now]. Uma sessão de toques vai do primeiro
  /// ao último, mais o intervalo médio entre eles (o último encontro também
  /// levou tempo); um toque sozinho não soma tempo. Um trecho do cronômetro
  /// vai do início à parada, ou até [now] se ainda roda.
  factory HuntStats.of(List<HuntEvent> events, {required DateTime now}) {
    final sorted = [...events]..sort((a, b) => a.at.compareTo(b.at));
    final sessions = <HuntSession>[];
    final perDay = <DateTime, int>{};
    final daySessions = <DateTime, List<HuntSession>>{};
    void close(HuntSession s) {
      sessions.add(s);
      (daySessions[huntDay(s.start)] ??= []).add(s);
    }

    // Os toques.
    DateTime? first;
    DateTime? last;
    var taps = 0;
    var counted = 0;
    void closeTaps() {
      if (first == null) return;
      final span = last!.difference(first!);
      close((
        start: first!,
        active: taps > 1 ? span + span ~/ (taps - 1) : Duration.zero,
        count: counted,
      ));
      first = last = null;
      taps = counted = 0;
    }

    // O cronômetro.
    DateTime? running;
    for (final e in sorted) {
      final day = huntDay(e.at);
      switch (e.kind) {
        case HuntLogKind.count:
          perDay[day] = (perDay[day] ?? 0) + e.value;
          if (last != null && e.at.difference(last!) > gap) closeTaps();
          first ??= e.at;
          last = e.at;
          taps++;
          counted += e.value;
        case HuntLogKind.start:
          running ??= e.at;
        case HuntLogKind.stop:
          if (running case final since?) {
            close((start: since, active: e.at.difference(since), count: 0));
            running = null;
          }
      }
    }
    final current = switch ((last, running)) {
      (_, final since?) => (
        start: since,
        active: now.difference(since),
        count: 0,
      ),
      (final at?, _) when now.difference(at) <= gap => (
        start: first!,
        active: () {
          final span = at.difference(first!);
          return taps > 1 ? span + span ~/ (taps - 1) : Duration.zero;
        }(),
        count: counted,
      ),
      _ => null,
    };
    closeTaps();
    if (running case final since?) {
      close((start: since, active: now.difference(since), count: 0));
    }
    // Os dias do cronômetro também contam como dias caçados.
    for (final day in daySessions.keys) {
      perDay[day] ??= 0;
    }
    sessions.sort((a, b) => a.start.compareTo(b.start));
    return HuntStats(
      active: sessions.fold(Duration.zero, (sum, s) => sum + s.active),
      sessions: sessions,
      perDay: perDay,
      daySessions: daySessions,
      current: current,
    );
  }

  /// A pausa que termina uma sessão (proposta aprovada no mock).
  static const gap = Duration(minutes: 30);

  /// O tempo ativo: a soma das sessões.
  final Duration active;

  final List<HuntSession> sessions;

  /// O quanto a contagem andou em cada dia com alguma ação.
  final Map<DateTime, int> perDay;

  /// As sessões de cada dia (pelo dia em que começaram).
  final Map<DateTime, List<HuntSession>> daySessions;

  /// A sessão de agora: o cronômetro rodando, ou toques há menos de
  /// [gap].
  final HuntSession? current;

  bool get isEmpty => perDay.isEmpty;

  int get days => perDay.length;

  /// O dia com mais encontros, se algum somou.
  MapEntry<DateTime, int>? get bestDay {
    MapEntry<DateTime, int>? best;
    for (final e in perDay.entries) {
      if (e.value > 0 && (best == null || e.value > best.value)) best = e;
    }
    return best;
  }

  /// Encontros por hora de tempo ativo, se deu tempo de medir.
  double? get perHour {
    final total = perDay.values.fold(0, (a, b) => a + b);
    final hours = active.inSeconds / 3600;
    return hours <= 0 || total <= 0 ? null : total / hours;
  }

  /// Os [count] dias até [today] (do mais antigo ao de hoje), com o quanto
  /// andou em cada; dia sem ação = 0.
  List<({DateTime day, int value})> lastDays(DateTime today, int count) => [
    for (var i = count - 1; i >= 0; i--)
      // Pelo calendário: o horário de verão não desloca o dia.
      if (DateTime(today.year, today.month, today.day - i) case final d)
        (day: d, value: max(0, perDay[d] ?? 0)),
  ];
}
