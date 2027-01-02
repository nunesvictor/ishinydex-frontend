import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/sync/sync_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Liga o sync à vida do app: ao abrir (que também conclui um login que
/// voltou do Dropbox), ao voltar para o app depois de usar outro (no
/// iPhone, o app da Tela de Início fica em segundo plano, sem reabrir) e
/// quando o iOS o acorda em segundo plano (#500).
/// Quando um sync traz mudanças de outro aparelho, avisa com um SnackBar
/// curto (a tela já se atualizou sozinha).
class SyncLifecycle extends ConsumerStatefulWidget {
  const SyncLifecycle({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SyncLifecycle> createState() => _SyncLifecycleState();
}

class _SyncLifecycleState extends ConsumerState<SyncLifecycle> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(syncControllerProvider.notifier);
    final started = Future.microtask(controller.start);
    unawaited(started);
    // O iOS pode acordar o app para sincronizar (#500): depois de abrir,
    // que lê a sessão.
    unawaited(
      ref.read(backgroundSyncProvider).listen(() async {
        await started;
        return await controller.syncInBackground();
      }),
    );
    _listener = AppLifecycleListener(
      onResume: () => unawaited(controller.sync()),
    );
    ref.listenManual(syncControllerProvider.select((s) => s.pulls), (
      before,
      after,
    ) {
      if (after > (before ?? 0)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.syncPulled),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
