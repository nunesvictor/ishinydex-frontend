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
}
