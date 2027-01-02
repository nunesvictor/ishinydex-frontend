import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/shiny_hunts/data/last_hunt_storage.dart';
import 'package:ishinydex/features/shortcuts/data/native_shortcuts.dart';
import 'package:ishinydex/features/shortcuts/data/shortcuts_storage.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/shortcuts/shortcuts_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/helpers.dart';

ShortcutsSnapshot _snapshot({ShortcutTimer? timer}) => ShortcutsSnapshot(
  timer: timer,
  locale: 'pt',
  hunts: [
    (
      id: 3,
      name: 'Clamperl',
      count: 2100,
      unit: 'encontros',
      sprite: 'https://s/350.png',
      odds: '1/4096',
      game: 'Ultra Moon',
      step: 2,
    ),
  ],
  defaultHunt: 3,
  cooldown: const Duration(milliseconds: 500),
  vibrate: true,
  texts: (
    counted: '{name}: {count} {unit}',
    noHunt: 'Nenhuma',
    wait: 'Calma',
    continueHunt: 'Continuar caçada',
    found: 'Encontrei!',
    hunts: 'Caçadas',
    timerSession: 'nesta sessão',
    timerSince: 'desde',
    stopTimer: 'Parar o cronômetro',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ShortcutLaunch.parse', () {
    test('as anotações do lado nativo', () {
      expect(ShortcutLaunch.parse('hunts'), const OpenHunts());
      expect(ShortcutLaunch.parse('focus:3'), const OpenHuntFocus(3));
      expect(ShortcutLaunch.parse('found:7'), const OpenHuntFound(7));
    });

    test('o resto não abre nada', () {
      for (final raw in [
        null,
        '',
        'hunts:1',
        'focus',
        'focus:x',
        'found:1:2',
        'outra:1',
      ]) {
        expect(ShortcutLaunch.parse(raw), isNull, reason: raw);
      }
    });

    test('igualdade', () {
      expect(const OpenHunts().hashCode, const OpenHunts().hashCode);
      expect(const OpenHuntFocus(3), isNot(const OpenHuntFocus(4)));
      expect(const OpenHuntFocus(3), isNot(const OpenHuntFound(3)));
      expect(const OpenHuntFocus(3).hashCode, 3);
      expect(const OpenHuntFound(3).hashCode, -3);
    });
  });

  group('defaultShortcutHunt', () {
    const hunts = [
      (
        id: 1,
        name: 'A',
        count: 0,
        unit: '',
        sprite: null,
        odds: null,
        game: null,
        step: 1,
      ),
      (
        id: 2,
        name: 'B',
        count: 0,
        unit: '',
        sprite: null,
        odds: null,
        game: null,
        step: 1,
      ),
    ];

    test('a escolhida, a última usada, a primeira', () {
      expect(defaultShortcutHunt(hunts, fixed: 2, last: 1), 2);
      expect(defaultShortcutHunt(hunts, fixed: 9, last: 2), 2);
      expect(defaultShortcutHunt(hunts, fixed: null, last: 9), 1);
      expect(defaultShortcutHunt(const [], fixed: 1, last: 1), isNull);
    });
  });

  test('a cópia em JSON', () {
    expect(_snapshot().toJson(), {
      'locale': 'pt',
      'defaultHunt': 3,
      'cooldownMs': 500,
      'vibrate': true,
      'hunts': [
        {
          'id': 3,
          'name': 'Clamperl',
          'count': 2100,
          'unit': 'encontros',
          'sprite': 'https://s/350.png',
          'odds': '1/4096',
          'game': 'Ultra Moon',
          'step': 2,
        },
      ],
      'texts': {
        'counted': '{name}: {count} {unit}',
        'noHunt': 'Nenhuma',
        'wait': 'Calma',
        'continue': 'Continuar caçada',
        'found': 'Encontrei!',
        'hunts': 'Caçadas',
        'timerSession': 'nesta sessão',
        'timerSince': 'desde',
        'stopTimer': 'Parar o cronômetro',
      },
      'timer': null,
    });
    // O cronômetro da Live Activity (#496): os horários em segundos.
    final timer = _snapshot(
      timer: (
        id: 9,
        name: 'Type: Null',
        sprite: null,
        subtitle: 'Ultra Moon · Soft reset',
        since: DateTime.fromMillisecondsSinceEpoch(1767096000500),
        session: DateTime.fromMillisecondsSinceEpoch(1767096060000),
      ),
    ).toJson()['timer'];
    expect(timer, {
      'id': 9,
      'name': 'Type: Null',
      'sprite': null,
      'subtitle': 'Ultra Moon · Soft reset',
      'since': 1767096000.5,
      'session': 1767096060,
    });
  });

  group('guardados no aparelho', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('Ajustes → Atalhos e Siri', () async {
      const storage = PrefsShortcutsStorage();
      expect(await storage.read(), defaultShortcutsSettings);
      await storage.write((fixedHunt: 4, vibrate: false));
      expect(await storage.read(), (fixedHunt: 4, vibrate: false));
      await storage.write((fixedHunt: null, vibrate: true));
      expect(await storage.read(), defaultShortcutsSettings);

      final memory = InMemoryShortcutsStorage();
      await memory.write((fixedHunt: 1, vibrate: true));
      expect(await memory.read(), (fixedHunt: 1, vibrate: true));
    });

    test('a última caçada usada', () async {
      const storage = PrefsLastHuntStorage();
      expect(await storage.read(), isNull);
      await storage.write(5);
      expect(await storage.read(), 5);
      final memory = InMemoryLastHuntStorage(2);
      expect(await memory.read(), 2);
      await memory.write(3);
      expect(await memory.read(), 3);
    });
  });

  group('lado nativo', () {
    test('só no app do iPhone', () {
      expect(
        nativeShortcutsFor(web: false, platform: TargetPlatform.iOS),
        isA<ChannelNativeShortcuts>(),
      );
      expect(
        nativeShortcutsFor(web: true, platform: TargetPlatform.iOS),
        isA<NoNativeShortcuts>(),
      );
      expect(
        nativeShortcutsFor(web: false, platform: TargetPlatform.android),
        isA<NoNativeShortcuts>(),
      );
      final container = createContainer();
      expect(container.read(nativeShortcutsProvider), isA<NoNativeShortcuts>());
      expect(
        container.read(shortcutsStorageProvider),
        isA<PrefsShortcutsStorage>(),
      );
    });

    test('sem lado nativo, nada', () async {
      const none = NoNativeShortcuts();
      expect(none.available, isFalse);
      await none.publish(_snapshot());
      final taken = await none.take();
      expect(taken.deltas, isEmpty);
      expect(taken.launch, isNull);
      expect(taken.taps, isEmpty);
      expect(taken.stops, isEmpty);
      expect(await none.changes.isEmpty, isTrue);
    });

    test(
      'pelo canal: manda a cópia, pega as anotações, ouve o aviso',
      () async {
        const channel = MethodChannel('ishinydex/shortcuts');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        Object? taken = {
          'deltas': {'3': 2, 'x': 1, '4': 'y'},
          'launch': 'focus:3',
          // Cada toque com o horário (#508); o malformado fica de fora.
          'taps': [
            [3, 1767096000.5, 1],
            [3, 1767096060, 1],
            ['x', 1, 1],
          ],
          // O botão de parar da Live Activity (#496).
          'stops': [
            [9, 1767096120],
            ['x', 1],
          ],
        };
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'take' ? taken : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final native = ChannelNativeShortcuts();
        expect(native.available, isTrue);
        await native.publish(_snapshot());
        expect(calls.single.method, 'publish');
        expect(calls.single.arguments, _snapshot().toJson());

        final first = await native.take();
        expect(first.deltas, {3: 2});
        expect(first.launch, const OpenHuntFocus(3));
        expect(first.taps, [
          (
            hunt: 3,
            at: DateTime.fromMillisecondsSinceEpoch(1767096000500),
            delta: 1,
          ),
          (
            hunt: 3,
            at: DateTime.fromMillisecondsSinceEpoch(1767096060000),
            delta: 1,
          ),
        ]);
        expect(first.stops, [
          (hunt: 9, at: DateTime.fromMillisecondsSinceEpoch(1767096120000)),
        ]);
        taken = null;
        final second = await native.take();
        expect(second.deltas, isEmpty);
        expect(second.launch, isNull);
        expect(second.taps, isEmpty);
        expect(second.stops, isEmpty);

        final heard = expectLater(native.changes, emits(null));
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('changed')),
          (_) {},
        );
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('outro')),
          (_) {},
        );
        await heard;
      },
    );
  });
}
