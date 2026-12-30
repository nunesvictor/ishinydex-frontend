#!/usr/bin/env bash
# Assina o Runner.app sem certificado (ad hoc), só para embutir as permissões
# (#485): o BariStore registra os App Groups com que o app chega assinado
# (teste de viabilidade, ishinydex#340) e assina tudo de novo na instalação.
# Sem isso, o widget não divide a cópia das caçadas com o app.
#
# Uso: bash tool/ios_sign_adhoc.sh build/ios/iphoneos/Runner.app
# De dentro do frontend (os .entitlements estão em ios/). Só no macOS.
set -euo pipefail

app="${1:?caminho do Runner.app}"
here="$(cd "$(dirname "$0")/.." && pwd)"

# De dentro para fora: os frameworks, a extensão e, por último, o app.
for framework in "$app"/Frameworks/*.framework "$app"/Frameworks/*.dylib; do
  [[ -e "$framework" ]] && codesign --force --sign - "$framework"
done
widget="$app/PlugIns/HuntsWidget.appex"
codesign --force --sign - --entitlements "$here/ios/HuntsWidget/HuntsWidget.entitlements" "$widget"
codesign --force --sign - --entitlements "$here/ios/Runner/Runner.entitlements" "$app"

codesign -d --entitlements - "$widget"
codesign -d --entitlements - "$app"
