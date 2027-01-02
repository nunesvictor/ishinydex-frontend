import 'package:flutter/services.dart';
import 'package:ishinydex/features/spotlight/domain/spotlight.dart';

/// O índice do Spotlight (#501), no lado nativo
/// (`SpotlightBridge.swift`).
abstract interface class SpotlightIndex {
  /// Só o app do iPhone tem; na web, não há busca do sistema.
  bool get available;

  /// Troca o índice inteiro por [entries]. O lado nativo não refaz nada se
  /// a lista for a mesma da última vez (nem entre aberturas do app).
  Future<void> replace(List<SpotlightEntry> entries);
}

/// Sem lado nativo (a web, os testes): nada a fazer.
class NoSpotlightIndex implements SpotlightIndex {
  const NoSpotlightIndex();

  @override
  bool get available => false;

  @override
  Future<void> replace(List<SpotlightEntry> entries) async {}
}

/// Pelo canal `ishinydex/spotlight`.
class ChannelSpotlightIndex implements SpotlightIndex {
  const ChannelSpotlightIndex([
    this._channel = const MethodChannel('ishinydex/spotlight'),
  ]);

  final MethodChannel _channel;

  @override
  bool get available => true;

  @override
  Future<void> replace(List<SpotlightEntry> entries) => _channel
      .invokeMethod<void>('replace', [for (final e in entries) e.toJson()]);
}

/// O do app do iPhone; nos outros, nenhum.
SpotlightIndex spotlightIndexFor({
  required bool web,
  required TargetPlatform platform,
}) => !web && platform == TargetPlatform.iOS
    ? const ChannelSpotlightIndex()
    : const NoSpotlightIndex();
