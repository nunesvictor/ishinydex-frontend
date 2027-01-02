import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/spotlight/domain/spotlight.dart';
import 'package:ishinydex/features/spotlight/spotlight_providers.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Mantém o índice do Spotlight (#501) em dia com o catálogo, as formas
/// que a pessoa tem, as caçadas e o idioma. Fora do app do iPhone, ou sem
/// catálogo, não faz nada.
///
/// O índice só vai ao lado nativo quando muda: o `build` roda a cada
/// mudança dos providers, e a lista é comparada com a última enviada.
class SpotlightLifecycle extends ConsumerStatefulWidget {
  const SpotlightLifecycle({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SpotlightLifecycle> createState() => _SpotlightLifecycleState();
}

class _SpotlightLifecycleState extends ConsumerState<SpotlightLifecycle> {
  String? _sent;

  void _replace(List<SpotlightEntry> entries) {
    final json = jsonEncode([for (final e in entries) e.toJson()]);
    if (json == _sent) return;
    _sent = json;
    unawaited(ref.read(spotlightIndexProvider).replace(entries));
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogLoadProvider)?.catalog;
    if (ref.watch(spotlightIndexProvider).available && catalog != null) {
      final owned = ref.watch(ownedFormsProvider).value;
      final hunts = ref.watch(shinyHuntsProvider).value;
      if (owned != null && hunts != null) {
        _replace(
          spotlightEntries(
            catalog: catalog,
            owned: owned,
            hunts: hunts,
            l10n: context.l10n,
          ),
        );
      }
    }
    return widget.child;
  }
}
