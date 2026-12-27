import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/personal_dex/data/last_dex_storage.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/personal_dex/presentation/hunts_page.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/pending_deposits.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';

/// O depósito falha quando [fail] está ligado.
class _Failing extends FakeBackend {
  bool fail = false;

  @override
  Future<Slot> deposit({required int slotId, required int specimenId}) {
    if (fail) throw const NotFoundFailure();
    return super.deposit(slotId: slotId, specimenId: specimenId);
  }

  @override
  Future<Slot> withdraw(int slotId) {
    if (fail) throw const NotFoundFailure();
    return super.withdraw(slotId);
  }
}

Future<void> _openHunts(WidgetTester tester) async {
  ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
      .read(routerProvider)
      .go(Routes.hunts(dexId: 1));
  await tester.pumpAndSettle();
}

Finder _banner() => find.byKey(const ValueKey('pending-banner'));

Finder _depositIn(Finder of, [String label = 'Depositar']) =>
    find.descendant(of: of, matching: find.widgetWithText(FilledButton, label));

/// Um shiny dex com a casa 1 (o normal nela) e a 2 vazia, a mesma forma;
/// um outro shiny dex com a casa 3. Dois shinies livres.
({_Failing backend, int dex, int other}) _seed() {
  final fake = _Failing()..addForm(id: 1, name: 'bulbasaur');
  final dex = fake.addDex(name: 'Shiny', isShinyDex: true);
  final other = fake.addDex(name: 'Outro', isShinyDex: true);
  fake
    ..addBox(dexId: dex, name: 'HOME 1', formIds: [1, 1])
    ..addBox(dexId: other, name: 'Outro 1', formIds: [1]);
  return (backend: fake, dex: dex, other: other);
}

void main() {
  for (final (size, px) in [(compactSize, 400), (expandedSize, 1400)]) {
    testWidgets('o aviso da Faltam e a folha ($px)', (tester) async {
      await pumpFullApp(tester, size: size);
      await _openHunts(tester);

      // A semente tem 9 shinies livres, cada um com a casa vazia no dex.
      expect(find.text('9 esperando depósito'), findsOneWidget);
      expect(find.textContaining('Charizard, Butterfree'), findsOneWidget);
      expect(find.text('10 para caçar'), findsOneWidget);

      await tester.tap(_depositIn(_banner()));
      await tester.pumpAndSettle();
      expect(find.text('Esperando depósito'), findsOneWidget);
      expect(
        find.text(
          'Shinies dos Espécimes que ainda não estão numa box do Shiny '
          'Living Dex.',
        ),
        findsOneWidget,
      );
      // Um de cada vez: o Charizard sai da folha.
      final sheet = find.byKey(const ValueKey('pending-sheet'));
      final first = find
          .descendant(of: sheet, matching: find.byType(OutlinedButton))
          .first;
      await tester.tap(first);
      await tester.pumpAndSettle();
      // A linha sai; sem aviso, que cobriria o botão de baixo.
      expect(find.text('Depositado'), findsNothing);
      expect(find.text('8 esperando depósito'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Charizard')),
        findsNothing,
      );

      // Os outros de uma vez: a folha fecha e o aviso some.
      await tester.ensureVisible(find.text('Depositar os 8'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Depositar os 8'));
      await tester.pumpAndSettle();
      expect(find.text('8 depositados'), findsOneWidget);
      expect(sheet, findsNothing);
      expect(_banner(), findsNothing);
      expect(find.text('10 para caçar'), findsOneWidget);
    });
  }

  testWidgets('a opção da Situação mostra os caçados, com o botão', (
    tester,
  ) async {
    await pumpFullApp(tester, size: compactSize);
    await _openHunts(tester);

    await tester.tap(find.widgetWithText(FilterChip, 'Situação'));
    await tester.pumpAndSettle();
    expect(
      find.text('O shiny já está nos Espécimes, mas não numa box'),
      findsOneWidget,
    );
    await tester.tap(find.text('Mostrar os caçados sem depósito'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // Com a opção, o aviso sai: os caçados estão na lista, marcados.
    expect(find.text('19 para caçar'), findsOneWidget);
    expect(_banner(), findsNothing);
    final charizard = find.ancestor(
      of: find.text('Charizard'),
      matching: find.byType(HuntTile),
    );
    expect(
      find.descendant(
        of: charizard,
        matching: find.text('Caçado · falta depositar'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: charizard, matching: find.byType(OutlinedButton)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Depositado'), findsOneWidget);
    expect(find.text('18 para caçar'), findsOneWidget);
  });

  testWidgets('no wide, a marca fica na linha do item', (tester) async {
    await pumpFullApp(tester);
    await _openHunts(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Situação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mostrar os caçados sem depósito'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(PendingTag), findsWidgets);
    expect(find.byType(PendingDepositButton), findsWidgets);
  });

  testWidgets('em inglês', (tester) async {
    await pumpFullApp(tester, language: AppLanguage.en);
    await _openHunts(tester);
    expect(find.text('9 waiting to be deposited'), findsOneWidget);
    await tester.tap(_depositIn(_banner(), 'Deposit'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting to be deposited'), findsOneWidget);
    expect(find.text('Deposit all 9'), findsOneWidget);
  });

  testWidgets('a folha: troca o normal; a falha vira aviso', (tester) async {
    final seed = _seed();
    final fake = seed.backend;
    await fake.deposit(slotId: 1, specimenId: fake.addSpecimen(formId: 1));
    fake.addSpecimen(formId: 1, isShiny: true);
    await pumpWidgetApp(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPendingDepositsSheet(context, seed.dex),
            child: const Text('abrir'),
          ),
        ),
      ),
      overrides: [fakeBackendProvider.overrideWithValue(fake)],
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('HOME 1 · linha 1, coluna 1'), findsOneWidget);
    expect(
      find.text('Troca o normal que está lá; ele volta aos Espécimes'),
      findsOneWidget,
    );
    fake.fail = true;
    await tester.tap(find.text('Depositar').last);
    await tester.pumpAndSettle();
    expect(find.text('Não encontrado.'), findsOneWidget);
    // A folha continua aberta.
    expect(find.text('Esperando depósito'), findsOneWidget);
  });

  testWidgets('a folha: troca o shiny do GO (#488)', (tester) async {
    final fake = _Failing()..addForm(id: 1, name: 'wailmer');
    final dex = fake.addDex(name: 'Shiny', isShinyDex: true);
    fake.addBox(dexId: dex, name: 'HOME 1', formIds: [1]);
    await fake.deposit(
      slotId: 1,
      specimenId: fake.addSpecimen(formId: 1, isShiny: true, isFromGo: true),
    );
    fake.addSpecimen(formId: 1, isShiny: true);
    const query = HuntQuery(reasons: [HuntReason.noShiny, HuntReason.fromGo]);
    await pumpWidgetApp(
      tester,
      Scaffold(
        body: Column(
          children: [
            PendingBanner(dexId: dex, query: query),
            const Expanded(child: SizedBox()),
          ],
        ),
      ),
      overrides: [fakeBackendProvider.overrideWithValue(fake)],
    );
    await tester.pumpAndSettle();
    expect(find.text('1 esperando depósito'), findsOneWidget);
    await tester.tap(_depositIn(_banner()));
    await tester.pumpAndSettle();
    expect(
      find.text('Troca o shiny que está lá; ele volta aos Espécimes'),
      findsOneWidget,
    );
    await tester.tap(find.text('Depositar').last);
    await tester.pumpAndSettle();
    expect((await fake.fetchSlot(1)).specimen?.isFromGo, isFalse);
  });

  group('no Encontrei!', () {
    Future<void> pump(
      WidgetTester tester,
      _Failing fake,
      int specimenId, {
      int? huntsDex,
    }) async {
      final lastDex = InMemoryLastDexStorage();
      if (huntsDex != null) await lastDex.writeHunts(huntsDex);
      await pumpWidgetApp(
        tester,
        Scaffold(
          body: ListView(children: [HuntDepositOffer(specimenId: specimenId)]),
        ),
        overrides: [
          fakeBackendProvider.overrideWithValue(fake),
          lastDexStorageProvider.overrideWithValue(lastDex),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('dois dex: vem marcado o da aba Caçadas; desfazer', (
      tester,
    ) async {
      final seed = _seed();
      final fake = seed.backend;
      final shiny = fake.addSpecimen(formId: 1, isShiny: true);
      await pump(tester, fake, shiny, huntsDex: seed.other);

      expect(find.text('Depositar agora?'), findsOneWidget);
      // Uma opção por dex: a primeira casa vazia de cada.
      final other = tester.widget<RadioGroup<int>>(
        find.byType(RadioGroup<int>),
      );
      expect(other.groupValue, seed.other);
      await tester.tap(find.byKey(ValueKey('deposit-dex-${seed.dex}')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
        seed.dex,
      );
      await tester.tap(find.text('Depositar'));
      await tester.pumpAndSettle();
      expect(find.text('Depositado'), findsOneWidget);
      expect(find.text('Shiny · HOME 1 · linha 1, coluna 1'), findsOneWidget);
      expect((await fake.fetchSlot(1)).specimen?.id, shiny);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect((await fake.fetchSlot(1)).specimen, isNull);
      expect(find.text('Depositar agora?'), findsOneWidget);
    });

    testWidgets('uma casa só, com o normal: desfazer devolve o normal', (
      tester,
    ) async {
      final fake = _Failing()..addForm(id: 1, name: 'bulbasaur');
      final dex = fake.addDex(name: 'Shiny', isShinyDex: true);
      fake.addBox(dexId: dex, name: 'HOME 1', formIds: [1]);
      final normal = fake.addSpecimen(formId: 1);
      await fake.deposit(slotId: 1, specimenId: normal);
      final shiny = fake.addSpecimen(formId: 1, isShiny: true);
      await pump(tester, fake, shiny);

      expect(find.byType(RadioGroup<int>), findsNothing);
      expect(find.text('Shiny · HOME 1 · linha 1, coluna 1'), findsOneWidget);
      expect(
        find.text('Troca o normal que está lá; ele volta aos Espécimes'),
        findsOneWidget,
      );
      await tester.tap(find.text('Depositar'));
      await tester.pumpAndSettle();
      expect((await fake.fetchSlot(1)).specimen?.id, shiny);
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect((await fake.fetchSlot(1)).specimen?.id, normal);
    });

    testWidgets('as falhas viram aviso', (tester) async {
      final seed = _seed();
      final fake = seed.backend;
      final shiny = fake.addSpecimen(formId: 1, isShiny: true);
      await pump(tester, fake, shiny);

      fake.fail = true;
      await tester.tap(find.text('Depositar'));
      await tester.pumpAndSettle();
      expect(find.text('Não encontrado.'), findsOneWidget);
      expect(find.text('Depositar agora?'), findsOneWidget);

      fake.fail = false;
      await tester.tap(find.text('Depositar'));
      await tester.pumpAndSettle();
      fake.fail = true;
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(find.text('Depositado'), findsOneWidget);
    });

    testWidgets('sem casa, nada', (tester) async {
      final seed = _seed();
      final fake = seed.backend;
      final normal = fake.addSpecimen(formId: 1);
      await pump(tester, fake, normal + 1000);
      expect(find.text('Depositar agora?'), findsNothing);
    });
  });
}
