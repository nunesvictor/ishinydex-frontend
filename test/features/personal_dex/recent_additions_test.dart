import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/clock.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/recent_additions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/helpers.dart';
import '../../helpers/mocks.dart';

const _box = BoxRef(id: 1, name: 'HOME 23', position: 1);
const _dex = PersonalDex(
  id: 1,
  name: 'Shiny Living Dex',
  total: 9,
  registered: 5,
);

/// Quarta, 16 de dezembro de 2026, 15h.
final _now = DateTime(2026, 12, 16, 15);

Slot _slot(int id, String name, DateTime at) => Slot(
  id: id,
  box: _box,
  row: 1,
  col: id - 1,
  form: FormRef(
    id: id,
    name: name,
    pokeapiId: id,
    spriteUrl: '',
    shinySpriteUrl: '',
  ),
  specimen: SpecimenSummary(id: id),
  depositedAt: at.toUtc(),
);

void main() {
  late MockPersonalDexRepository repository;

  setUp(() => repository = MockPersonalDexRepository());

  Future<void> pump(
    WidgetTester tester, {
    Size size = compactSize,
    Locale locale = portuguese,
  }) async {
    await pumpWidgetApp(
      tester,
      const Scaffold(body: RecentAdditionsView(dex: _dex)),
      size: size,
      locale: locale,
      overrides: [
        personalDexRepositoryProvider.overrideWithValue(repository),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    await tester.pumpAndSettle();
  }

  void answer(List<Slot> slots, {int undated = 0}) =>
      when(() => repository.fetchRecentAdditions(1))
          .thenAnswer((_) async => (slots: slots, undated: undated));

  for (final size in [compactSize, expandedSize]) {
    testWidgets('agrupa por Hoje, Ontem, Esta semana e mês '
        '(${size.width.toInt()}px)', (tester) async {
      answer([
        _slot(1, 'vivillon-poke-ball', DateTime(2026, 12, 16, 14, 32)),
        _slot(2, 'fuecoco', DateTime(2026, 12, 16, 9, 10)),
        _slot(3, 'sprigatito', DateTime(2026, 12, 15, 21, 47)),
        _slot(4, 'charizard', DateTime(2026, 12, 14, 8)),
        _slot(5, 'pikachu', DateTime(2026, 11, 28, 8)),
        _slot(6, 'eevee', DateTime(2025, 11, 2, 8)),
      ], undated: 812);
      await pump(tester, size: size);
      expect(find.text('Últimas adições'), findsOneWidget);
      expect(find.text('Shiny Living Dex'), findsOneWidget);
      for (final title in ['Hoje', 'Ontem', 'Esta semana', 'Novembro']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('14:32'), findsOneWidget);
      expect(find.text('21:47'), findsOneWidget);
      expect(find.text('seg.'), findsOneWidget);
      expect(find.text('28/11'), findsOneWidget);
      expect(find.text('HOME 23 · linha 2, coluna 1'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('recent-undated')),
        200,
      );
      // De outro ano, o mês leva o ano.
      expect(find.text('Novembro de 2025'), findsOneWidget);
      expect(
        find.text(
          '812 casas foram preenchidas antes da v2.29.0 e não têm a data do '
          'depósito, então não aparecem aqui.',
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('em inglês, sem nada com data', (tester) async {
    answer(const [], undated: 1);
    await pump(tester, locale: english);
    expect(find.text('Recent additions'), findsOneWidget);
    expect(
      find.text('No dated additions yet. New deposits show up here.'),
      findsOneWidget,
    );
    expect(
      find.text(
        '1 slot was filled before v2.29.0 and has no deposit date, so it '
        "doesn't show up here.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('vazio de vez: sem o aviso', (tester) async {
    answer(const []);
    await pump(tester);
    expect(find.byKey(const ValueKey('recent-undated')), findsNothing);
  });

  testWidgets('erro com retry', (tester) async {
    var calls = 0;
    when(() => repository.fetchRecentAdditions(1)).thenAnswer((_) async {
      if (calls++ == 0) throw const DataFailure(Problem.invalidData());
      return (slots: const <Slot>[], undated: 0);
    });
    await pump(tester);
    expect(find.text('Dados inválidos.'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nenhuma adição'), findsOneWidget);
  });

  for (final size in [compactSize, expandedSize]) {
    testWidgets('showRecentAdditions devolve a casa tocada '
        '(${size.width.toInt()}px)', (tester) async {
      answer([_slot(1, 'fuecoco', DateTime(2026, 12, 16, 9))]);
      Slot? picked;
      await pumpWidgetApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await showRecentAdditions(context, dex: _dex),
            child: const Text('abrir'),
          ),
        ),
        size: size,
        overrides: [
          personalDexRepositoryProvider.overrideWithValue(repository),
          clockProvider.overrideWithValue(() => _now),
        ],
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fuecoco'));
      await tester.pumpAndSettle();
      expect(picked?.id, 1);
    });
  }
}
