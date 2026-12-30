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

  // A Siri não reconhecia "iShinyDex" falado (#503): os nomes alternativos
  // valem no lugar do nome do app nas frases dos Atalhos (#494).
  test('o Info.plist dá à Siri nomes alternativos do app', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>INAlternativeAppNames</key>'));
    for (final name in ['Shiny Dex', 'I Shiny Dex']) {
      expect(
        plist,
        matches(
          RegExp('<key>INAlternativeAppName</key>\\s*<string>$name</string>'),
        ),
      );
    }
  });
}
