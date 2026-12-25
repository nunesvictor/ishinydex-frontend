import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/shiny_hunts/data/hunt_cooldown_storage.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/helpers.dart';

void main() {
  test('no shared_preferences: desligado até ligar', () async {
    SharedPreferences.setMockInitialValues({});
    const storage = PrefsHuntCooldownStorage();
    expect(await storage.read(), isFalse);
    await storage.write(on: true);
    expect(await storage.read(), isTrue);
  });

  test('o provider lê a escolha guardada e grava a troca', () async {
    final storage = InMemoryHuntCooldownStorage(true);
    final container = createContainer(
      overrides: [huntCooldownStorageProvider.overrideWithValue(storage)],
    );
    expect(container.read(huntCooldownProvider), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(huntCooldownProvider), isTrue);
    await container.read(huntCooldownProvider.notifier).toggle();
    expect(container.read(huntCooldownProvider), isFalse);
    expect(await storage.read(), isFalse);
  });

  test('trocar antes da leitura chegar: vale a troca', () async {
    final container = createContainer(
      overrides: [
        huntCooldownStorageProvider.overrideWithValue(
          InMemoryHuntCooldownStorage(),
        ),
      ],
    );
    expect(container.read(huntCooldownProvider), isFalse);
    await container.read(huntCooldownProvider.notifier).toggle();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(huntCooldownProvider), isTrue);
  });

  test('o padrão é o shared_preferences', () {
    expect(
      createContainer().read(huntCooldownStorageProvider),
      isA<PrefsHuntCooldownStorage>(),
    );
  });
}
