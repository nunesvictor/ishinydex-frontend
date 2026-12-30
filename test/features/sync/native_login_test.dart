import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/sync/data/native_login.dart';
import 'package:ishinydex/features/sync/sync_providers.dart';

import '../../helpers/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('o canal: a volta e a janela fechada', () async {
    const channel = MethodChannel('ishinydex/login');
    final answers = <String?>['ishinydex://dropbox?code=a', null];
    final calls = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.arguments);
          expect(call.method, 'authenticate');
          return answers.removeAt(0);
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    const login = ChannelNativeLogin();
    expect(login.available, isTrue);
    final url = Uri.parse('https://www.dropbox.com/oauth2/authorize');
    expect(
      await login.authenticate(url, scheme: 'ishinydex'),
      Uri.parse('ishinydex://dropbox?code=a'),
    );
    expect(await login.authenticate(url, scheme: 'ishinydex'), isNull);
    expect(calls.first, {'url': url.toString(), 'scheme': 'ishinydex'});
  });

  test('só o app do iPhone tem a janela', () async {
    expect(
      nativeLoginFor(web: false, platform: TargetPlatform.iOS),
      isA<ChannelNativeLogin>(),
    );
    expect(
      nativeLoginFor(web: true, platform: TargetPlatform.iOS),
      isA<NoNativeLogin>(),
    );
    const none = NoNativeLogin();
    expect(none.available, isFalse);
    expect(await none.authenticate(Uri(), scheme: 'x'), isNull);
    // Nos testes (Android), o padrão é sem janela.
    expect(createContainer().read(nativeLoginProvider).available, isFalse);
  });
}
