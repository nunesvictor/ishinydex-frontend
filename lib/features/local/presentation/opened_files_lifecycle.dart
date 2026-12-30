import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/features/local/local_data_providers.dart';
import 'package:ishinydex/features/local/presentation/local_data_tiles.dart';
import 'package:material_ui/material_ui.dart';

/// Liga o "Abrir com" (#499) à vida do app: ao abrir, ao voltar para a
/// frente e quando o lado nativo avisa, pega o arquivo que chegou e mostra
/// a mesma confirmação de Ajustes › Importar dados. Fora do app do iPhone
/// (ou sem o modo local), não faz nada.
class OpenedFilesLifecycle extends ConsumerStatefulWidget {
  const OpenedFilesLifecycle({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<OpenedFilesLifecycle> createState() =>
      _OpenedFilesLifecycleState();
}

class _OpenedFilesLifecycleState extends ConsumerState<OpenedFilesLifecycle> {
  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _changes;

  /// Um de cada vez: o aviso do lado nativo e a volta ao app chegam juntos.
  Future<void> _taking = Future.value();

  @override
  void initState() {
    super.initState();
    final opened = ref.read(openedFilesProvider);
    if (!opened.available || ref.read(localDataProvider) == null) return;
    _changes = opened.changes.listen((_) => _take());
    _lifecycle = AppLifecycleListener(onResume: _take);
    _take();
  }

  void _take() => _taking = _taking.then((_) async {
    ({String name, Map<String, dynamic> file})? picked;
    DataFailure? failure;
    try {
      picked = await ref.read(localDataActionsProvider).takeOpened();
    } on DataFailure catch (error) {
      failure = error;
    }
    if (picked == null && failure == null) return;
    // A tela por baixo chega primeiro: a confirmação abre por cima dela.
    await WidgetsBinding.instance.endOfFrame;
    final router = ref.read(routerProvider);
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (!mounted || context == null || !context.mounted) return;
    if (failure != null) {
      notifyData(context, context.failureText(failure));
      return;
    }
    await confirmImport(context, ref, picked!);
  });

  @override
  void dispose() {
    _lifecycle?.dispose();
    unawaited(_changes?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
