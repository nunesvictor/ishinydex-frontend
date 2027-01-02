import 'dart:async';

import 'package:ishinydex/features/shortcuts/data/native_shortcuts.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';

/// O lado nativo dos testes: guarda o que o app manda e entrega o que o
/// teste anotou.
class FakeNativeShortcuts implements NativeShortcuts {
  final published = <ShortcutsSnapshot>[];
  Map<int, int> deltas = {};
  ShortcutLaunch? launch;
  List<ShortcutTap> taps = [];
  List<TimerStop> stops = [];
  final _changes = StreamController<void>.broadcast();
  int takes = 0;

  @override
  bool get available => true;

  @override
  Future<void> publish(ShortcutsSnapshot snapshot) async =>
      published.add(snapshot);

  @override
  Future<PendingShortcuts> take() async {
    takes++;
    final taken = (deltas: deltas, launch: launch, taps: taps, stops: stops);
    deltas = {};
    taps = [];
    stops = [];
    launch = null;
    return taken;
  }

  /// O lado nativo anotou algo com o app aberto.
  void notify() => _changes.add(null);

  @override
  Stream<void> get changes => _changes.stream;
}
