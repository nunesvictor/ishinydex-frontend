import 'dart:async';

import 'package:flutter/services.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';

/// O lado nativo dos Atalhos (#494) e das ações rápidas (#498).
abstract interface class NativeShortcuts {
  /// Só o app do iPhone tem; na web, nada aparece.
  bool get available;

  /// Manda a cópia do que o lado nativo precisa para agir sozinho.
  Future<void> publish(ShortcutsSnapshot snapshot);

  /// Pega (e apaga lá) o que o lado nativo fez com o app fechado.
  Future<PendingShortcuts> take();

  /// Avisa quando o lado nativo anotou algo com o app aberto.
  Stream<void> get changes;
}

/// Sem lado nativo (a web, os testes): nada a fazer.
class NoNativeShortcuts implements NativeShortcuts {
  const NoNativeShortcuts();

  @override
  bool get available => false;

  @override
  Future<void> publish(ShortcutsSnapshot snapshot) async {}

  @override
  Future<PendingShortcuts> take() async => (
    deltas: <int, int>{},
    launch: null,
    taps: const <ShortcutTap>[],
    stops: const <TimerStop>[],
  );

  @override
  Stream<void> get changes => const Stream.empty();
}

/// Pelo canal `ishinydex/shortcuts` (`ShortcutsBridge.swift`).
class ChannelNativeShortcuts implements NativeShortcuts {
  ChannelNativeShortcuts([
    this._channel = const MethodChannel('ishinydex/shortcuts'),
  ]) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _changes.add(null);
    });
  }

  final MethodChannel _channel;
  final _changes = StreamController<void>.broadcast();

  @override
  bool get available => true;

  @override
  Future<void> publish(ShortcutsSnapshot snapshot) =>
      _channel.invokeMethod<void>('publish', snapshot.toJson());

  @override
  Future<PendingShortcuts> take() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('take');
    final deltas = <int, int>{
      for (final MapEntry(:key, :value)
          in ((raw?['deltas'] as Map?) ?? const {}).entries)
        if (int.tryParse('$key') case final id? when value is int) id: value,
    };
    return (
      deltas: deltas,
      launch: ShortcutLaunch.parse(raw?['launch'] as String?),
      taps: [
        for (final tap in (raw?['taps'] as List?) ?? const [])
          if (tap case [final num hunt, final num seconds, final num delta])
            (
              hunt: hunt.toInt(),
              at: DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round()),
              delta: delta.toInt(),
            ),
      ],
      stops: [
        for (final stop in (raw?['stops'] as List?) ?? const [])
          if (stop case [final num hunt, final num seconds])
            (
              hunt: hunt.toInt(),
              at: DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round()),
            ),
      ],
    );
  }

  @override
  Stream<void> get changes => _changes.stream;
}
