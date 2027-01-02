import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/sync/data/background_sync.dart';
import 'package:ishinydex/features/sync/sync_providers.dart';

import '../../helpers/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('o canal: avisa que está pronto e atende o pedido do iOS', () async {
    const channel = MethodChannel('ishinydex/background_sync');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(() => channel.setMethodCallHandler(null));

    const native = ChannelBackgroundSync();
    expect(native.available, isTrue);
    var runs = 0;
    await native.listen(() async {
      runs++;
      return true;
    });
    expect(calls, ['ready']);

    Object? answer;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('sync')),
      (data) => answer = channel.codec.decodeEnvelope(data!),
    );
    expect(runs, 1);
    expect(answer, isTrue);

    // Outro método: o Dart não conhece.
    ByteData? unknown;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('outro')),
      (data) => unknown = data,
    );
    expect(unknown, isNull);
  });

  test('só o app do iPhone tem; os padrões', () async {
    expect(
      backgroundSyncFor(web: false, platform: TargetPlatform.iOS),
      isA<ChannelBackgroundSync>(),
    );
    expect(
      backgroundSyncFor(web: true, platform: TargetPlatform.iOS),
      isA<NoBackgroundSync>(),
    );
    const none = NoBackgroundSync();
    expect(none.available, isFalse);
    await none.listen(() async => true);
    final container = createContainer();
    expect(container.read(backgroundSyncProvider), isA<NoBackgroundSync>());
    expect(
      (container.read(
        backgroundSyncStorageProvider,
      ) as PrefsLocalDataStorage).key,
      'ishinydex.sync.background',
    );
  });
}
