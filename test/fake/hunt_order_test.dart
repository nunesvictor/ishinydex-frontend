import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';

import '../fixtures/catalog_fixture.dart';

/// A ordem das caçadas (#514): da última atividade para a mais antiga, a
/// mesma no app, no widget e nos Atalhos.
void main() {
  test(
    'da última atividade para a mais antiga; no empate, a mais nova',
    () async {
      final backend = FakeBackend.fromCatalog(
        Catalog.fromJson(catalogJson(), spriteBase: Env.defaultSpritesBaseUrl),
      );
      final day = DateTime(2026, 12, 2);
      Future<ShinyHunt> add(ShinyHunt h) => backend.saveShinyHunt(h);
      Future<List<int>> order() async => [
        for (final h in await backend.fetchShinyHunts()) h.id,
      ];

      // Sem data nenhuma: a mais nova primeiro.
      final a = await add(const ShinyHunt(id: 0, form: 1));
      final b = await add(const ShinyHunt(id: 0, form: 2));
      expect(await order(), [b.id, a.id]);

      // O início conta.
      final c = await add(ShinyHunt(id: 0, form: 3, startedAt: day));
      expect(await order(), [c.id, b.id, a.id]);

      // Um +1 depois do início de c: a sobe.
      await backend.saveShinyHunt(
        a.copyWith(count: 1),
        at: day.add(const Duration(days: 1)),
      );
      expect(await order(), [a.id, c.id, b.id]);

      // A pausa também é atividade.
      await backend.saveShinyHunt(
        b.copyWith(paused: true, pausedAt: day.add(const Duration(days: 2))),
      );
      expect(await order(), [b.id, a.id, c.id]);

      // O cronômetro rodando, desde depois de tudo.
      final timed = await add(
        ShinyHunt(id: 0, form: 133, unit: 'hours', startedAt: day),
      );
      await backend.saveShinyHunt(
        timed.copyWith(runningSince: day.add(const Duration(days: 3))),
      );
      expect((await order()).first, timed.id);

      // Num mesmo dia, o último toque do registro vale.
      await backend.saveShinyHunt(
        c.copyWith(count: 1),
        at: day.add(const Duration(days: 4, hours: 1)),
      );
      await backend.saveShinyHunt(
        (await backend.fetchShinyHunts())
            .firstWhere((h) => h.id == a.id)
            .copyWith(count: 2),
        at: day.add(const Duration(days: 4)),
      );
      expect((await order()).take(2), [c.id, a.id]);
    },
  );
}
