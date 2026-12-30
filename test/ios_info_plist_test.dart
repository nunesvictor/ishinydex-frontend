import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// O Info.plist do app iOS não roda código; este teste só garante que a
// categoria (#443) continua declarada. A Biblioteca de Apps do iPhone agrupa
// os apps por ela; sem a chave, o .ipa instalado por sideload aparece num
// grupo com o nome do dono da conta Apple que assina.

void main() {
  test('o Info.plist declara a categoria do app', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(
      plist,
      matches(
        RegExp(
          r'<key>LSApplicationCategoryType</key>\s*'
          r'<string>public\.app-category\.utilities</string>',
        ),
      ),
    );
  });

  // O "Abrir com" do arquivo de dados e a pasta do app no Arquivos (#499).
  test('o Info.plist abre JSON e mostra a pasta no app Arquivos', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<string>public.json</string>'));
    for (final key in [
      'UIFileSharingEnabled',
      'LSSupportsOpeningDocumentsInPlace',
    ]) {
      expect(plist, matches(RegExp('<key>$key</key>\\s*<true/>')));
    }
  });

  // O widget (#485) abre o app por ishinydex://; o Swift trata o endereço,
  // e o Flutter não o recebe como rota.
  test('o Info.plist registra o esquema do app para o widget', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<string>ishinydex</string>'));
    expect(
      plist,
      matches(RegExp(r'<key>FlutterDeepLinkingEnabled</key>\s*<false/>')),
    );
  });

  // O app e o widget dividem a cópia das caçadas pelo mesmo App Group.
  test('o app e o widget declaram o mesmo App Group', () {
    for (final path in [
      'ios/Runner/Runner.entitlements',
      'ios/HuntsWidget/HuntsWidget.entitlements',
    ]) {
      expect(
        File(path).readAsStringSync(),
        contains('<string>group.dev.nunesvictor.ishinydex</string>'),
      );
    }
  });
}
