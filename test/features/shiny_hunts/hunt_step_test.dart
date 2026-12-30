import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_lists.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';

const _methods = [
  ShinyMethod(
    id: 'random',
    label: 'Encontro aleatório',
    units: ['encounters', 'hours'],
    versions: {},
  ),
  ShinyMethod(id: 'sos', label: 'SOS', units: ['encounters'], versions: {}),
];

final _rules = {
  'random': const OddsRule(
    method: 'random',
    versions: {},
    kind: OddsKind.chance,
    odds: 100,
  ),
  'sos': const OddsRule(
    method: 'sos',
    versions: {},
    kind: OddsKind.chance,
    odds: 100,
    steps: [ChainStep(0, odds: 100), ChainStep(10, odds: 50)],
  ),
};

/// O passo do +1 (#509).
void main() {
  late FakeBackend backend;
  late int saveId;

  setUp(() async {
    backend = FakeBackend.seeded();
    final ot = backend.addTrainer(
      name: 'Ash',
      trainerId: '1',
      version: 'scarlet',
    );
    saveId = (await backend.createSave(trainerId: ot)).id;
  });

  Future<ShinyHunt> add(ShinyHunt hunt) => backend.saveShinyHunt(hunt);

  Future<ShinyHunt> hunt(int id) async =>
      (await backend.fetchShinyHunts()).firstWhere((h) => h.id == id);

  Future<void> pump(WidgetTester tester, Widget child, {Locale? locale}) =>
      pumpWidgetApp(
        tester,
        child,
        locale: locale ?? portuguese,
        hunts: backend,
        overrides: [
          fakeBackendProvider.overrideWithValue(backend),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 30, 10)),
          shinyMethodsProvider.overrideWithValue(
            (_, {fromGo = false, formId}) => _methods,
          ),
          huntableInProvider.overrideWithValue((_, _) => true),
          oddsRuleProvider.overrideWithValue((method, _) => _rules[method]),
        ],
      );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  test(
    'o passo grava só quando não é 1, volta pelo arquivo e é validado',
    () async {
      final one = await add(
        ShinyHunt(id: 0, form: 1, save: saveId, method: 'random'),
      );
      final two = await add(
        ShinyHunt(id: 0, form: 4, save: saveId, method: 'random', step: 2),
      );
      final rows = backend.records['shinyHunts']!;
      expect(
        rows.firstWhere((h) => h['id'] == one.id).containsKey('step'),
        isFalse,
      );
      expect(rows.firstWhere((h) => h['id'] == two.id)['step'], 2);

      final other = FakeBackend.seeded()..replaceRecords(backend.records);
      final back = await other.fetchShinyHunts();
      expect(back.firstWhere((h) => h.id == one.id).step, 1);
      expect(back.firstWhere((h) => h.id == two.id).step, 2);

      await expectLater(
        add(two.copyWith(step: 0)),
        throwsA(isA<ValidationFailure>()),
      );
    },
  );

  test('o +2 anda a cadeia e as odds encontro a encontro', () {
    const hunt = ShinyHunt(id: 1, form: 1, method: 'sos', chain: 9);
    final two = hunt.advanced(_rules['sos']!, 2, hasCharm: false);
    final ones = hunt
        .advanced(_rules['sos']!, 1, hasCharm: false)
        .advanced(_rules['sos']!, 1, hasCharm: false);
    expect(two.count, 2);
    expect(two.chain, 11);
    expect(two.miss, closeTo(ones.miss!, 1e-12));
  });

  testWidgets('cartão: +2 e −2; o −2 para no 0, tocando ou segurando', (
    tester,
  ) async {
    final h = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'random',
        count: 3,
        step: 2,
      ),
    );
    await pump(tester, const Scaffold(body: HuntCards(paused: false)));
    await tester.pumpAndSettle();

    await tap(tester, find.widgetWithText(FilledButton, '2'));
    expect((await hunt(h.id)).count, 5);
    await tap(tester, find.byTooltip('Menos 2 (segure para repetir)'));
    expect((await hunt(h.id)).count, 3);
    expect(find.byKey(const ValueKey('hunt-minus-step')), findsOne);
    await tap(tester, find.byKey(const ValueKey('hunt-minus-step')));
    await tap(tester, find.byKey(const ValueKey('hunt-minus-step')));
    expect((await hunt(h.id)).count, 0);

    // Segurar: com 3, o −2 tira 2 e depois só o 1 que sobra.
    await backend.saveShinyHunt((await hunt(h.id)).copyWith(count: 3));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, const Scaffold(body: HuntCards(paused: false)));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('hunt-minus-step'))),
    );
    await tester.pump(kLongPressTimeout);
    await tester.pump(const Duration(milliseconds: 1250));
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await hunt(h.id)).count, 0);
  });

  testWidgets('modo foco: o selo e o menu abrem o passo; com 1, sem selo', (
    tester,
  ) async {
    final h = await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
    );
    await pump(tester, HuntFocusPage(huntId: h.id));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hunt-step-chip')), findsNothing);

    await tap(tester, find.byTooltip('Mais ações'));
    expect(find.text('Cada toque soma 1'), findsOne);
    await tap(tester, find.text('Passo do +1'));
    expect(find.byKey(const ValueKey('hunt-step-sheet')), findsOne);
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('hunt-step-picker')),
        matching: find.text('3'),
      ),
    );
    expect(find.byKey(const ValueKey('hunt-step-sheet')), findsNothing);
    expect((await hunt(h.id)).step, 3);
    expect(find.text('Passo 3'), findsOne);
    expect(find.widgetWithText(FilledButton, '3'), findsOne);

    await tap(tester, find.widgetWithText(FilledButton, '3'));
    expect((await hunt(h.id)).count, 13);
    expect(find.text('+3'), findsOne);

    await tap(tester, find.text('Passo 3'));
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('hunt-step-picker')),
        matching: find.text('1'),
      ),
    );
    expect((await hunt(h.id)).step, 1);
    expect(find.byKey(const ValueKey('hunt-step-chip')), findsNothing);
  });

  testWidgets('em inglês', (tester) async {
    final h = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'random',
        count: 10,
        step: 2,
      ),
    );
    await pump(tester, HuntFocusPage(huntId: h.id), locale: english);
    await tester.pumpAndSettle();
    expect(find.text('Step 2'), findsOne);
    expect(find.byTooltip('Minus 2 (hold to repeat)'), findsOne);
    await tap(tester, find.text('Step 2'));
    expect(find.text('Step of +1'), findsOne);
    expect(
      find.text(
        'How much each tap adds. For hunting on several devices at once: '
        'one tap counts the whole round.',
      ),
      findsOne,
    );
    expect(
      find.text(
        'The minus button takes away the same step. It also applies to the '
        '+1 in Shortcuts and the widget.',
      ),
      findsOne,
    );
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('More actions'));
    expect(find.text('Each tap adds 2'), findsOne);
  });

  testWidgets('formulário: o passo na edição; no cronômetro, some', (
    tester,
  ) async {
    final h = await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random'),
    );
    await pump(tester, const Scaffold(body: HuntCards(paused: false)));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Mais ações'));
    await tap(tester, find.text('Editar'));
    expect(find.text('Passo do +1'), findsOne);
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('hunt-step-picker')),
        matching: find.text('4'),
      ),
    );
    await tap(tester, find.text('horas'));
    expect(find.byKey(const ValueKey('hunt-step-picker')), findsNothing);
    await tap(tester, find.text('encontros'));
    await tap(tester, find.text('Salvar'));
    expect((await hunt(h.id)).step, 4);
  });
}
