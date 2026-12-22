import 'package:intl/intl.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/core/utils/origin_mark.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/l10n/app_localizations.dart';

/// Os textos dos modelos de espécimes no idioma da tela
/// (ishinydex-frontend#178): o domínio guarda só os valores.
extension SpecimenLabels on AppLocalizations {
  /// "Só as possíveis em Scarlet, o jogo do OT." ou, sem ele (ou no GO
  /// Park), "...com a marca Hisui." (#439). `null` sem jogo nem marca.
  String? ballScope({String? version, String? mark}) =>
      _byOrigin(version, mark, ballScopeGame, ballScopeMark);

  /// "A Feather Ball não é possível em Scarlet, o jogo do OT." ou "...com a
  /// marca Hisui." (#439). `null` sem jogo nem marca.
  String? ballNotPossible(String ball, {String? version, String? mark}) =>
      _byOrigin(
        version,
        mark,
        (game) => ballNotPossibleGame(ball, game),
        (label) => ballNotPossibleMark(ball, label),
      );

  String? _byOrigin(
    String? version,
    String? mark,
    String Function(String game) ofGame,
    String Function(String mark) ofMark,
  ) {
    if (version != null && mark != OriginMark.go.slug) {
      return ofGame(versionLabel(version));
    }
    return switch (OriginMark.fromSlug(mark)) {
      final m? => ofMark(m.label),
      null => null,
    };
  }

  /// Por onde a Pokébola [ball] chega no jogo (#439); capturar, o caminho
  /// comum, não tem texto.
  String? ballPath(String ball, BallPath? path) => switch (path) {
    null || BallPath.capture => null,
    BallPath.egg => ballPathEgg,
    BallPath.gift => ballPathGift,
    BallPath.doubt when ball == 'cherish-ball' => ballPathGiftDoubt,
    BallPath.doubt => ballPathDoubt,
  };

  String ordering(SpecimenOrdering ordering) => switch (ordering) {
    SpecimenOrdering.box => orderingBox,
    SpecimenOrdering.national => orderingNational,
    SpecimenOrdering.capturedDesc => orderingCapturedDesc,
    SpecimenOrdering.capturedAsc => orderingCapturedAsc,
    SpecimenOrdering.createdDesc => orderingCreatedDesc,
    SpecimenOrdering.depositedDesc => orderingDepositedDesc,
  };

  /// Nome do status base ([FormStat.stat]) como nos jogos.
  String stat(String stat) => switch (stat) {
    'hp' => statHp,
    'attack' => statAttack,
    'defense' => statDefense,
    'special-attack' => statSpecialAttack,
    'special-defense' => statSpecialDefense,
    'speed' => statSpeed,
    _ => prettifyName(stat),
  };

  /// A unidade de um método de shiny (`resets`, `encounters`...).
  String huntUnit(String unit) => switch (unit) {
    'encounters' => unitEncounters,
    'hours' => unitHours,
    'resets' => unitResets,
    'eggs' => unitEggs,
    'chains' => unitChains,
    'runs' => unitRuns,
    'raids' => unitRaids,
    'hordes' => unitHordes,
    'combo' => unitCombo,
    _ => unit,
  };

  /// `"4.213 resets"` (o número no formato do idioma), ou `"38 h 30 min"`
  /// em horas (a contagem são minutos).
  String huntCount(int count, String? unit) {
    if (unit == 'hours') {
      final (h, m) = (count ~/ 60, count % 60);
      return m == 0 ? '$h h' : (h == 0 ? '$m min' : '$h h $m min');
    }
    final number = NumberFormat.decimalPattern(localeName).format(count);
    return unit == null ? number : '$number ${huntUnit(unit)}';
  }

  /// Quanto durou a caçada, de [start] até [end]: `"12 dias"`, `"3 meses"`,
  /// `"2 anos"`. No mesmo dia, `"menos de um dia"`.
  String huntDuration(DateTime start, DateTime end) {
    final days = end.difference(start).inDays;
    if (days < 1) return durationUnderADay;
    if (days < 30) return durationDays(days);
    if (days < 365) return durationMonths(days ~/ 30);
    return durationYears(days ~/ 365);
  }

  /// `"hoje"`, `"há 1 dia"`, `"há 203 dias"` ([daysSince]).
  String awayFor(DateTime since, {DateTime? today}) =>
      switch (daysSince(since, today: today)) {
        <= 0 => awayToday,
        final days => awayDaysAgo(days),
      };

  /// Explicação do "Tenho o Shiny Charm" do [save], com onde o Charm não
  /// vale no jogo dele.
  String shinyCharmHint(Save save) {
    final exceptions = switch (save.trainer.version) {
      'sword' || 'shield' => charmExceptSwordShield,
      'brilliant-diamond' || 'shining-pearl' => charmExceptBdsp,
      'scarlet' || 'violet' => charmExceptScarletViolet,
      'legends-za' => charmExceptLegendsZa,
      _ => null,
    };
    return exceptions == null ? charmHint : charmHintExcept(exceptions);
  }

  /// "Galar nº 383", "Tundra Coroada nº 139 (DLC)", "Aventura Dinamax
  /// (DLC)", com o nome da pokédex já no idioma da tela ([name]).
  String pokedexEntry(PokedexEntry entry, String name) {
    final number = entry.number;
    final text = number == null ? name : pokedexNumber(name, '$number');
    return entry.dlc ? '$text (DLC)' : text;
  }

  /// A chave do idioma nos `labels` do catálogo (`en` ou `pt-BR`).
  String get _catalogLanguage => localeName.startsWith('pt') ? 'pt-BR' : 'en';

  /// O rótulo de uma opção do catálogo no idioma da tela; num catálogo
  /// antigo (sem `labels`), o `label` em pt-BR.
  String choice(Choice choice) =>
      choice.labels[_catalogLanguage] ?? choice.label;

  /// As [choices] com o `label` no idioma da tela, para os seletores (que
  /// mostram e buscam pelo `label`).
  List<Choice> choicesIn(List<Choice> choices) => [
    for (final c in choices) c.copyWith(label: choice(c)),
  ];

  /// O rótulo do [value] entre as [choices], no idioma da tela (valor sem
  /// opção: formatado; `null` ou vazio: `null`).
  String? choiceOf(List<Choice>? choices, String? value) {
    if (value == null || value.isEmpty) return null;
    return switch (choices?.where((c) => c.value == value).firstOrNull) {
      final c? => choice(c),
      null => prettifyName(value),
    };
  }
}
