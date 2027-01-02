import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_lists.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';
import 'hunt_guide_fixture.dart';

void main() {
  late FakeBackend backend;
  late int scarlet;

  setUp(() async {
    backend = FakeBackend.fromCatalog(huntCatalog());
    scarlet = (await backend.fetchSaves())
        .firstWhere((s) => s.trainer.version == 'scarlet')
        .id;
  });

  group('o backend local (#476)', () {
    test('recusa um método que não vale para a forma no jogo', () async {
      await expectLater(
        backend.saveShinyHunt(
          ShinyHunt(id: 0, form: 133, save: scarlet, method: 'sos'),
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.fieldErrors['method'],
            'method',
            [const Problem.methodNotForForm()],
          ),
        ),
      );
      final ok = await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 133, save: scarlet, method: 'random'),
      );
      // Sem mudar o método nem o save, nada se confere de novo.
      await backend.saveShinyHunt(ok.copyWith(count: 5));
      // Sem save, ou forma sem dados no catálogo: nada se filtra.
      await backend.saveShinyHunt(
        const ShinyHunt(id: 0, form: 133, method: 'sos'),
      );
      await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 150, save: scarlet, method: 'sos'),
      );
    });
  });

  group('o Começar caçada', () {
    Future<void> pump(WidgetTester tester, {String? method}) async {
      final form = backend.formRefOf(133)!;
      await pumpWidgetApp(
        tester,
        Scaffold(
          body: HuntSheet(form: form, save: scarlet, method: method),
        ),
        overrides: [fakeBackendProvider.overrideWithValue(backend)],
      );
      await tester.pumpAndSettle();
    }

    for (final size in [compactSize, expandedSize]) {
      testWidgets(
        'só os métodos que valem, e quantos ficaram de fora ($size)',
        (tester) async {
          await setScreenSize(tester, size);
          await pump(tester, method: 'eggs');
          expect(find.byKey(const ValueKey('hunt-methods-hidden')), findsOne);
          expect(
            find.textContaining('Outros 2 métodos do Scarlet não valem'),
            findsOne,
          );
          // A unidade do método escolhido pelo guia: ovos.
          final unit = tester.widget<SegmentedButton<String>>(
            find.byKey(const ValueKey('field-hunt-unit')),
          );
          expect(unit.selected, {'eggs'});
        },
      );
    }

    testWidgets('em inglês, um só de fora', (tester) async {
      // O Vaporeon no Sword: só o encontro aleatório; sem save do Sword, o
      // do Scarlet não tem dados dele e nada se filtra.
      final ot = backend.addTrainer(
        name: 'Ash',
        trainerId: '9',
        version: 'sword',
      );
      final sword = await backend.createSave(trainerId: ot);
      await pumpWidgetApp(
        tester,
        locale: english,
        Scaffold(
          body: HuntSheet(form: backend.formRefOf(134)!, save: sword.id),
        ),
        overrides: [
          fakeBackendProvider.overrideWithValue(backend),
          shinyMethodsProvider.overrideWithValue(
            (_, {fromGo = false, formId}) => const [
              ShinyMethod(
                id: 'random',
                label: 'Random',
                units: ['encounters'],
                versions: {'sword'},
              ),
              ShinyMethod(
                id: 'sos',
                label: 'SOS',
                units: ['encounters'],
                versions: {'sword'},
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          "1 other Sword method doesn't work for Vaporeon. "
          'See How to hunt, on its page.',
        ),
        findsOne,
      );
    });
  });

  group('o aviso no cartão (#476)', () {
    for (final size in [compactSize, expandedSize]) {
      testWidgets('caçada antiga com método que não vale: o aviso e a troca '
          '($size)', (tester) async {
        // Criada sem o save (nada se confere), e o save entra pelo backend
        // dos dados antigos: o seeded não tem os métodos por forma.
        final old = FakeBackend.seeded();
        final save = (await old.fetchSaves()).first;
        await old.saveShinyHunt(
          ShinyHunt(id: 0, form: 1, save: save.id, method: 'sos'),
        );
        await pumpWidgetApp(
          tester,
          size: size,
          const Scaffold(body: HuntCards(paused: false)),
          hunts: old,
          overrides: [
            fakeBackendProvider.overrideWithValue(old),
            huntMethodsOfProvider.overrideWithValue(
              (formId, version) => formId == 1 ? const ['random'] : null,
            ),
            shinyMethodsProvider.overrideWithValue(
              (_, {fromGo = false, formId}) => const [
                ShinyMethod(
                  id: 'random',
                  label: 'Random',
                  labels: {'pt-BR': 'Encontro aleatório'},
                  units: ['encounters'],
                  versions: {'scarlet'},
                ),
              ],
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('hunt-method-warning')), findsOne);
        expect(
          find.text(
            'sos não vale para o Bulbasaur no ${save.game}. '
            'A contagem continua como está.',
          ),
          findsOne,
        );
        await tester.tap(find.text('Trocar método'));
        await tester.pumpAndSettle();
        final sheet = tester.widget<HuntSheet>(find.byType(HuntSheet));
        expect(sheet.editing?.method, 'sos');
      });
    }

    testWidgets('em inglês, com o nome do método', (tester) async {
      final old = FakeBackend.seeded();
      final save = (await old.fetchSaves()).first;
      await old.saveShinyHunt(
        ShinyHunt(id: 0, form: 1, save: save.id, method: 'random'),
      );
      await pumpWidgetApp(
        tester,
        locale: english,
        const Scaffold(body: HuntCards(paused: false)),
        hunts: old,
        overrides: [
          fakeBackendProvider.overrideWithValue(old),
          huntMethodsOfProvider.overrideWithValue(
            (formId, version) => const ['eggs'],
          ),
          shinyMethodsProvider.overrideWithValue(
            (_, {fromGo = false, formId}) => const [
              ShinyMethod(
                id: 'random',
                label: 'Random encounters',
                units: ['encounters'],
                versions: {'scarlet'},
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          "Random encounters doesn't work for Bulbasaur in ${save.game}. "
          'The count stays as it is.',
        ),
        findsOne,
      );
      expect(find.text('Change method'), findsOne);
    });
  });
}
