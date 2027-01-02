# iPhone: atalho do Safari (PWA) e .ipa

> **Desatualizado em parte:** desde a v2.0.0 o app não tem servidor (sem
> login, sem API; os dados ficam no aparelho, com sync opcional pelo
> Dropbox). Trechos sobre login, token, API, Docker e nginx descrevem o
> modelo antigo. A revisão está em
> [ishinydex#49](https://github.com/nunesvictor/ishinydex/issues/49).

Há dois jeitos de ter o app no iPhone:

| | **Atalho do Safari / PWA** (o que usamos) | **.ipa nativo (sideload)** |
| --- | --- | --- |
| Como instala | Safari → Compartilhar → "Adicionar à Tela de Início" | Gerado no GitHub Actions e instalado com Sideloadly/AltStore |
| Custo | Zero | Zero (o repositório é público: minutos de macOS ilimitados) |
| Validade | Não expira | **7 dias** com Apple ID gratuito (1 ano com conta paga de US$ 99/ano) |
| Atualização | Automática a cada deploy | Novo build + reinstalar |
| Precisa de | O app no ar na rede local (`http://<ip-do-pc>:8090`) | Windows ou macOS com Sideloadly/AltServer (no Linux, só ferramentas não oficiais) |

A web já é requisito do projeto, então o atalho do Safari sai de graça e é o
caminho atual. O `.ipa` fica documentado como alternativa (ver o fim deste
guia).

---

## Atalho do Safari (PWA sem HTTPS)

### 1. App no ar

Build e hospedagem já estão resolvidos pelo compose do repositório principal
[ishinydex](https://github.com/nunesvictor/ishinydex) (nginx em `:8090`, app
compilado com `API_BASE_URL=/api`, guia de deploy local, removido na v2.0.0).
Não precisa de mais nada: nem HTTPS, nem domínio, nem build separado.

### 2. Instalar no iPhone

1. Com o iPhone na **mesma rede Wi-Fi** do PC, abra
   `http://<ip-do-pc>:8090` no **Safari** (ex.: `http://192.168.0.193:8090`).
2. Toque em **Compartilhar** → **Adicionar à Tela de Início**.
3. O ícone aparece na Tela de Início e o app abre em **tela cheia**, sem a
   barra do Safari, com o nome e o ícone do [manifest](../web/manifest.json)
   e das metatags `apple-mobile-web-app-*` do
   [index.html](../web/index.html).

**Barra de status (relógio, sinal, bateria):** acompanha o modo claro/escuro
do sistema. O iOS pinta a barra com o `theme-color` da página
(`apple-mobile-web-app-status-bar-style=default`) e escolhe o texto que
contrasta. O `index.html` traz um `theme-color` por modo (a cor do AppBar de
cada tema, conferida em `test/web_index_test.dart`), e o app atualiza a cor ao
trocar de modo com ele aberto (`Title` no `builder` de
[app.dart](../lib/app.dart)). Com Claro ou Escuro escolhido em Ajustes →
Aparência (#273), um script no `<head>` lê a escolha (`flutter.app_theme` no
`localStorage`) antes do app carregar, marca o `<html>` com `data-theme` e
põe a cor desse tema nas duas metas `theme-color`; o fundo e o splash seguem
o mesmo atributo. Trocar o tema com o app aberto muda o app na hora, mas a
barra só acompanha na próxima abertura (o WebKit não repinta, ver #290), e a
folha de Aparência avisa. Depois de mudar o `index.html`, remova e
recrie o atalho se a barra não mudar: o iOS guarda parte da configuração na
hora em que o atalho é criado.

Uso real testado em 30/09/2026. A decisão de não usar HTTPS está em
[ishinydex#10](https://github.com/nunesvictor/ishinydex/issues/10).

### No GitHub Pages (modo local): HTTPS e offline

No Pages (`https://nunesvictor.github.io/ishinydex/`), com HTTPS, o
navegador libera o **service worker**. O nosso ([web/sw.js](../web/sw.js))
guarda cada arquivo do app na primeira vez que ele é usado, sem lista fixa:

- versionados (`v/<hash>/`, inclusive o motor do Flutter em
  `v/<hash>/canvaskit/`): **cache primeiro**, porque nunca mudam (um build
  novo tem outro hash). O motor já ficou fora dessa pasta, em `canvaskit/`,
  com o mesmo endereço em toda versão: na troca do Flutter 3.47 → 3.50, o
  worker da versão anterior devolveu o motor antigo do cache, e o app novo
  parou no splash (#404);
- o resto do site (`index.html`, `flutter_bootstrap.js`, manifesto,
  `catalog/catalog.json`): **rede primeiro**, com o cache de reserva, então
  uma versão nova chega assim que há internet. O app nativo, sem service
  worker, não baixa o catálogo: ele vem dentro do app (#440, abaixo);
- sprites: cache primeiro, num cache próprio que sobrevive às versões (no
  app nativo, que não tem service worker, o `DiskCachedImage` faz o mesmo
  papel: #425);
- fontes do `fonts.gstatic.com`: idem, noutro cache (#337). O Flutter as
  baixa quando um texto usa um caractere que a Roboto não tem; sem elas,
  offline, o caractere vira um quadrado vazio. Por isso o gênero, o ✓ da
  habilidade e o ↳ do objetivo da caçada são ícones do app (#349), e não
  texto;
- `/api/`, `/admin/` e o que não é GET nunca passam pelo cache.

O cache tem a versão do build no nome (`__BUILD_VERSION__`, trocado no build
como no `flutter_bootstrap.js`); ao ativar uma versão nova, fica também a
anterior, para o app abrir offline mesmo logo depois de uma atualização.
Depois de um uso online, o app abre e funciona **sem internet**, porque os
dados já estão no aparelho.

"Na primeira vez que é usado" deixava buracos: uma marca de origem ou uma
fonte só usada numa tela que ainda não tinha sido aberta naquela versão
faltava offline. Por isso, uns segundos depois de abrir, o app
(`lib/core/web/offline_warmup.dart`) carrega todos os assets da versão
(cerca de 900 KB) e mede, fora da tela, um texto com esses caracteres. Com
internet, tudo isso passa pelo service worker e fica guardado.

### O que funciona e o que não funciona sem HTTPS

Em HTTP (fora de `localhost`), o navegador não libera recursos de "contexto
seguro": **service worker** e **WebCrypto**.

| Recurso | Sem HTTPS | Faz falta? |
| --- | --- | --- |
| Tela cheia, ícone e nome na Tela de Início | ✅ funciona | — |
| Login e uso normal do app | ✅ funciona | — |
| Atualização a cada deploy | ✅ automática (o `flutter_bootstrap.js` é sempre revalidado; guia de deploy local, removido na v2.0.0) | — |
| Token salvo | ✅ no `localStorage` ([`PrefsTokenStorage`](../lib/features/auth/data/token_storage.dart)), porque o armazenamento seguro da web depende de WebCrypto | Não: o app só é acessível na rede de casa |
| Uso **offline** | ❌ (precisa de service worker) | Não: sem o backend não há dados para mostrar |
| Cache do app para abrir sem rede | ❌ (service worker) | Não, pelo mesmo motivo |
| Notificações push | ❌ (service worker + HTTPS) | Não usamos |

### Com o servidor fora do ar

| Situação | O que o iPhone mostra |
| --- | --- |
| PC desligado, fora da rede ou nginx parado | O Safari mostra "não foi possível conectar ao servidor": não há nada para carregar. |
| Só o backend parado | O app carrega normalmente (o nginx serve os arquivos), e as telas que dependem da API mostram o erro do servidor (nginx responde **502**; issue #46). Ao subir o backend, "Tentar novamente" volta a funcionar. |
| Celular em outra rede (4G, outro Wi-Fi) | Não conecta: o endereço só existe na rede local. |

> **Se um dia precisar de HTTPS** (acesso fora de casa, offline, push): o
> caminho mais simples é o **Tailscale**. Com ele instalado no PC e no
> iPhone, `tailscale serve --bg --https=443 http://localhost:8090` publica a
> mesma porta com HTTPS válido num domínio `*.ts.net`, visível só para os seus
> dispositivos. App e API continuam na mesma origem, sem CORS e sem rebuild
> (o `API_BASE_URL=/api` é relativo).

---

## .ipa via GitHub Actions

> **Por que não é o caminho atual:** o atalho do Safari já dá tela cheia e
> atualização automática, sem custo nem validade. O `.ipa` sem conta paga
> **expira a cada 7 dias**; a conta da Apple custa **US$ 99/ano**. A
> instalação precisa de Sideloadly ou AltServer, que só existem
> oficialmente para Windows e macOS (no Linux, só o AltServer-Linux, não
> oficial). Para compilar localmente, só com um Mac. Fica aqui para o dia em
> que um app nativo fizer sentido.

O workflow [ios.yml](../.github/workflows/ios.yml) compila o app num runner
**macOS** (compilar para iOS exige Xcode) e gera um `.ipa` **sem assinatura**.
A assinatura é feita depois, na hora de instalar, pela ferramenta de sideload.

### Custo

O repositório é **público**, e em repositórios públicos os runners padrão do
GitHub (incluindo o `macos-latest`) são **gratuitos e ilimitados**. Se um dia
ele voltar a ser privado, o plano Free dá 2.000 minutos/mês, mas o macOS conta
**10×** (cerca de 200 minutos reais, ou 13–20 builds). Por isso o workflow
**só roda manualmente ou em tags**.

### 1. Configurar a URL da API (uma vez)

O app nativo não roda no `localhost` do PC, então a URL da API precisa ser
embutida no build. Como o repositório é público e os logs do Actions também,
guarde a URL num **secret**, que é mascarado nos logs:

- GitHub → *Settings* → *Secrets and variables* → *Actions* → aba *Secrets* →
  **New repository secret** → `API_BASE_URL` = `http://<ip-do-pc>:8090/api`
  (ou a URL HTTPS, se um dia houver).
  Ou pelo terminal: `gh secret set API_BASE_URL`.

O campo `api_base_url` ao disparar o workflow também funciona, mas o valor
aparece nos logs públicos.

> O `.ipa` é público (artifacts e releases de repositórios públicos podem ser
> baixados por qualquer pessoa) e contém a URL embutida. Com um IP da rede
> local (ou um domínio do Tailscale), isso não é um problema: a URL só
> responde dentro da sua rede.

> O `Info.plist` libera HTTP **apenas na rede local**
> (`NSAllowsLocalNetworking`), por exemplo `http://192.168.0.193:8090/api`.
> Fora da rede local, use HTTPS.

### 2. Gerar o .ipa

- **Manual**: GitHub → *Actions* → **iOS (.ipa)** → *Run workflow*.
- **Por tag**: `git tag v0.1.0 && git push origin v0.1.0`. O `.ipa` também é
  anexado a uma *Release*.

Ao terminar, baixe o artifact **ishinydex-ipa** na página da execução. Ele vem
num `.zip` com o `ishinydex-unsigned.ipa` dentro.

### 3. Instalar no iPhone (sideload)

**Não precisa de jailbreak.** A ferramenta assina o `.ipa` com o seu Apple ID
e instala via cabo ou Wi-Fi.

| Ferramenta | Sistemas | Observação |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Mais simples: arraste o `.ipa`, informe o Apple ID, conecte o iPhone |
| [AltStore](https://altstore.io) | Windows, macOS (AltServer) | **Renova sozinho** os 7 dias se o AltServer estiver rodando na mesma rede Wi-Fi |
| [AltServer-Linux](https://github.com/NyaMisty/AltServer-Linux) | Linux | Não oficial; funciona, mas dá mais trabalho |

Passos no iPhone, na primeira vez:

1. **Ajustes → Privacidade e Segurança → Modo de Desenvolvedor**: ativar e
   reiniciar (iOS 16+).
2. Depois de instalar: **Ajustes → Geral → VPN e Gerenciamento de
   Dispositivos** → confiar no seu Apple ID.

Limitações do Apple ID **gratuito**:

- o app **expira em 7 dias** (reinstale ou deixe o AltStore renovar);
- no máximo **3 apps** sideloaded ativos ao mesmo tempo;
- no máximo 10 App IDs novos a cada 7 dias.

Com a **conta paga** (Apple Developer Program), a assinatura vale 1 ano.

### Build local num Mac (alternativa)

Com um Mac e Xcode, dá para rodar direto no iPhone conectado:

1. `open ios/Runner.xcworkspace` → *Runner* → *Signing & Capabilities* →
   selecione seu *Team* (Apple ID).
2. `flutter run -d <iphone> --release --dart-define=API_BASE_URL=...`

A mesma regra de 7 dias vale para Apple ID gratuito.

### O que o app nativo faz diferente

O código é o mesmo do PWA. Onde o PWA conta com o navegador, o nativo usa o
sistema. As funções do navegador ficam em `lib/core/web/browser_web.dart` e,
fora dele, lançam `UnsupportedError`. Por isso, cada uso delas escolhe o
caminho pela plataforma (`kIsWeb`):

| | PWA (navegador) | App nativo |
| --- | --- | --- |
| Sprites e balls | service worker | `DiskCachedImage`, na pasta de cache (#425) |
| Catálogo e golpes | service worker (rede primeiro; golpes num cache próprio) | dentro do app, nos assets de `assets/catalog/` (#440) |
| Links externos | aba nova | navegador do sistema, pelo `url_launcher` (#429) |
| Compartilhar o card | Web Share | folha do iOS, pelo `share_plus` (#428); no iPad, com a origem do balão |
| Login do Dropbox | volta para a página | janela de login do iOS, que volta sozinha pela página de ponte (#421); colar o código fica de reserva (#420) |
| Tela acesa no modo foco | Screen Wake Lock API (ou um vídeo mudo, onde ela não existe), pelo `wakelock_plus` (#465); o selo "Tela acesa" só aparece se o navegador atendeu | `wakelock_plus` (#465) |
| Atalhos, Siri e Botão de Ação | não há | ações do app Atalhos, pelo App Intents (#494) |
| Ações rápidas no ícone | não há | "Continuar caçada", "Encontrei!" e "Caçadas" (#498) |
| Exportar dados | baixa o arquivo | grava na pasta do app (no app Arquivos), com "Compartilhar" no aviso (#499) |
| Importar tocando no arquivo | não há | "Abrir com" o iShinyDex, com a mesma confirmação de Ajustes (#499) |

**Catálogo embarcado (#440).** O build do `.ipa` (no repositório
`ishinydex`) copia para `assets/catalog/` o `catalog.json` e o arquivo dos
golpes da versão em `catalog.version` e passa
`--dart-define=EMBEDDED_CATALOG=true`. Com ele, o app lê os dois por
`rootBundle` (o pacote de assets do app), sem rede: abre e mostra os golpes
sem internet desde a primeira vez, e o catálogo é sempre o da versão do app.
Custa ~0,65 MB no `.ipa` (compactado) e ~7,3 MB instalado. Antes, o nativo
baixava o catálogo (1,7 MB) a cada abertura, com uma cópia em disco de
reserva (#427, apagada na primeira abertura da versão nova), e os golpes
(5,6 MB) a cada vez que a aba Times abria. Um catálogo novo chega com a
versão nova do app, como já acontecia: o catálogo só muda numa release.

As escolhas de links e compartilhamento ficam em
[external_actions.dart](../lib/core/platform/external_actions.dart).

### Atalhos, Siri e ações rápidas (#494, #498)

O app oferece ao iOS quatro ações (App Intents): "+1 na caçada", "Tirar 1 da
caçada", "Ver a contagem da caçada" e "Abrir a caçada no modo foco". Elas
aparecem sozinhas no app Atalhos, e daí vão para o Botão de Ação, o toque
duplo nas costas (Acessibilidade › Toque › Tocar Atrás) ou uma automação. A
Siri entende "Mais um no iShinyDex" e "Contagem no iShinyDex" sem configurar
nada. Nenhuma delas precisa da conta paga da Apple.

**O +1 roda sem abrir o app**, e aí o Flutter não está rodando. Por isso o
trabalho fica dividido:

1. O Dart manda ao lado nativo uma cópia do que ele precisa (a
   `ShortcutsSnapshot`): as caçadas ativas que contam encontros, a do +1, o
   intervalo no +1 (#473), a vibração e os textos já no idioma do app. Manda
   de novo sempre que algo disso muda (`ShortcutsLifecycle`, em
   `features/shortcuts`).
2. O Swift (`ios/Runner/ShortcutsBridge.swift`) guarda a cópia no
   `UserDefaults`, soma nela, responde à Siri com a contagem nova e anota o
   que somou em cada caçada.
3. Quando o app abre, volta para a frente ou recebe o aviso `changed` (o
   atalho rodou com o app aberto), o Dart pega as anotações (`take`) e aplica
   cada uma pelo `ShinyHuntActions.add`. As odds, a cadeia e o sync seguem
   como num +1 da tela. Desde a v2.36.0, o Swift anota também cada toque com
   o horário (`taps`: id, segundos desde 1970, quanto somou), e o Dart aplica
   um por um no horário dele, para o registro das sessões (#508) saber quando
   se caçou. O que sobra da soma (`deltas`), anotado por uma versão anterior,
   entra no horário da chegada.

Até o app abrir, o que um atalho contou fica só na cópia do lado nativo: não
entra no arquivo de dados nem no sync. Uma caçada que deixou de estar ativa
nesse meio tempo (terminou noutro aparelho) perde essa contagem.

A caçada do +1 é a escolhida em **Ajustes › Atalhos e Siri** ou, por padrão,
**a última usada neste aparelho**: a do último +1 ou −1, ou a última aberta
no modo foco (`lastHuntProvider`). Ela fica no `shared_preferences`, fora dos
dados, como o intervalo no +1. No app Atalhos, cada ação também aceita uma
caçada escolhida.

**Ações rápidas do ícone.** O Swift monta as ações a cada cópia nova:
"Continuar caçada" (com a contagem), "Encontrei!" e "Caçadas". O toque
chega pela cena, num `FlutterSceneLifeCycleDelegate` registrado pelo
registrar do plugin. Ele recebe tanto a abertura do app (o Flutter reentrega
a conexão da cena a quem se registra depois) quanto o app em segundo plano.
O Swift anota o destino (`focus:<id>`, `found:<id>` ou `hunts`), e o Dart o
abre por cima da aba Caçadas.

Os títulos das ações e as frases da Siri estão em inglês no Swift, com as
traduções em `ios/Runner/pt-BR.lproj` (`Localizable.strings` e
`AppShortcuts.strings`).

### "Abrir com" e a pasta no app Arquivos (#499)
- **`Info.plist`:**
  - `CFBundleDocumentTypes` com `public.json` põe o iShinyDex na lista do "Abrir com" e da folha de compartilhar, para qualquer arquivo JSON. O `LSHandlerRank` é `Alternate`: o app aparece na lista, mas não vira o padrão para abrir JSON.
  - `UIFileSharingEnabled` e `LSSupportsOpeningDocumentsInPlace` mostram a pasta Documents do app no app Arquivos, em "No meu iPhone › iShinyDex".
- **Exportar:** no app do iPhone, o arquivo vai para essa pasta (`AppFolder`, pelo `path_provider`). O aviso tem "Compartilhar", que abre a folha do iOS. Na web, continua baixando.
- **Abrir:** o arquivo chega ao Swift (`FilesBridge.swift`, pela cena: `openURLContexts`, ou as opções da conexão com o app fechado). O Swift lê o arquivo e o guarda até o Flutter pedir, pelo canal `ishinydex/files`.
- No Flutter, o `OpenedFilesLifecycle` (em `features/local`) pega o arquivo ao abrir, ao voltar ao app e no aviso do Swift. Ele mostra a mesma confirmação de Ajustes › Importar dados (`confirmImport`). Um arquivo que não é do iShinyDex mostra o erro de sempre.
- Os arquivos novos do Swift entram no projeto do Xcode pelo `xcodeproj` (Ruby): `ruby -e 'require "xcodeproj"; …'`. Assim não é preciso editar o `project.pbxproj` à mão, e dá para fazer isso sem um Mac.

### Login do Dropbox voltando ao app (#421)
- **O problema:** o Dropbox só volta para um endereço HTTPS registrado no painel do app. O app nativo não tem endereço HTTPS. Por isso, na #420 o login terminava com a pessoa copiando e colando o código.
- **A ponte:** o repositório principal publica no Pages a página `site/dropbox/`. Ela repassa o que o Dropbox mandou (`?code=…&state=…`, ou `?error=…`) para o esquema do app, `ishinydex://dropbox`. O endereço dela chega ao app no build do `.ipa` (`DROPBOX_REDIRECT_URL`), montado a partir do repositório. Ele também precisa estar em **Redirect URIs** no painel do Dropbox.
- **A janela:** `LoginBridge.swift` abre o login numa `ASWebAuthenticationSession`, a janela "Entrar com…" do iOS. Ela fecha quando a página navega para `ishinydex://` e entrega esse endereço ao Flutter (canal `ishinydex/login`). Quem pega o esquema é a própria janela, então ele não precisa estar no `Info.plist`.
- **No Flutter:** o `SyncController.connect` usa a janela quando ela existe e o build tem a ponte (`windowLogin`). A volta passa pelo mesmo `DropboxLogin.finish` da web, que confere o `state` e troca o código pelo refresh token.
  - Fechar a janela deixa tudo como antes.
  - "Não voltou ao app? Colar o código" (`connectWithCode`) é a reserva: o login da #420, sem a ponte.

### Widget das caçadas (#485)
O widget é uma extensão WidgetKit em Swift (`ios/HuntsWidget/`), um alvo próprio dentro do `.ipa`. O Flutter não desenha widgets do iOS. O app manda a cópia das caçadas que os Atalhos já usam, e o widget lê essa cópia.
- **Tamanhos:**
  - O pequeno mostra uma caçada: sprite, odds, contagem e +1. A contagem ocupa a largura toda, numa linha, e a fonte diminui sozinha (`minimumScaleFactor`).
  - O médio mostra até três caçadas, cada uma com o seu +1, sem as odds.
  - O da tela bloqueada só mostra a caçada; o iOS pede para desbloquear antes de um +1.
- **Qual caçada:** por padrão, "Automática", a mesma do +1 dos Atalhos. Ao editar o widget, dá para fixar uma caçada (`WidgetConfigurationIntent`). As outras caçadas do médio vêm na ordem da lista.
- **O espaço dividido (App Group):** o app e a extensão são processos diferentes. A cópia, as anotações do que foi contado e os sprites ficam no App Group (`Shared/HuntsShared.swift`, que entra nos dois alvos).
  - O nome do grupo vem da chave `ALTAppGroups` do `Info.plist`, que o BariStore grava na instalação, como no teste de viabilidade (ishinydex#340).
  - O BariStore só registra o grupo se o app chegar assinado com a permissão. O build faz uma assinatura ad hoc (sem certificado) com os `.entitlements` (`tool/ios_sign_adhoc.sh`), e o BariStore assina de novo.
  - Sem o grupo (instalado por outro caminho), o widget avisa, e os Atalhos continuam usando o UserDefaults do app.
- **O +1:** é um botão interativo do iOS 17 (`Button(intent:)`), que roda na extensão sem abrir o app. Ele soma na cópia e anota, com o mesmo intervalo dos Atalhos. O app aplica as anotações quando abre ou volta para a frente, pelo caminho de sempre. Na extensão não há vibração.
- **Os sprites:** o widget não deve baixar nada. Ao receber a cópia, o app baixa o sprite shiny de cada caçada, reduz para 120 px e o guarda no grupo.
- **Abrir o app:** tocar fora do +1 abre `ishinydex://focus/<id>`, e sem caçada abre `ishinydex://hunts`. O Swift (`ShortcutsBridge`) transforma o endereço no mesmo destino das ações rápidas. O esquema está no `Info.plist`, com o `FlutterDeepLinkingEnabled` desligado para o Flutter não tratar o endereço como rota.
- **Redesenhar:** o app pede (`WidgetCenter.reloadAllTimelines`) quando a cópia muda; depois de um +1 do widget, o iOS redesenha sozinho.
- **O alvo no Xcode:** criado com o `xcodeproj` (Ruby), como os arquivos Swift. Ele é iOS 17 (o app continua iOS 15). A cópia da extensão para `PlugIns` fica antes do "Thin Binary" do Flutter; depois dele, o Xcode acusa um ciclo.

### Cronômetro na tela bloqueada e na Dynamic Island (#496)
Só nas caçadas por tempo, por decisão do usuário: nas de toque, a pessoa está com o modo foco aberto. É uma Live Activity (ActivityKit) desenhada pela mesma extensão do widget (`HuntTimerLiveActivity`, em `HuntsWidget.swift`).
- **Começa e termina com o cronômetro:** o Dart põe o cronômetro que corre na cópia dos Atalhos (`ShortcutsSnapshot.timer`, montado por `shortcutTimer`). Ao receber a cópia, o Swift (`HuntTimerActivities.sync`, em `Shared/HuntTimerActivity.swift`) começa, mantém ou encerra a atividade. Vale para qualquer jeito de começar ou parar: o cartão, o modo foco, "Encontrei!", Pausar ou outro aparelho pelo sync. Como a cópia chega com o app na frente, é aí que a atividade começa, como o iOS exige.
- **O relógio corre pelo iOS:** `Text(data, style: .timer)`, sem o app atualizar nada e sem push de servidor. A cópia manda o começo da contagem total (o começo da sessão menos o tempo somado antes) e o começo da sessão.
- **Parar ali mesmo:** o botão é um `LiveActivityIntent` (iOS 17), que roda no processo do app sem abri-lo. Ele anota a parada com o horário (`stops`, no App Group), encerra a atividade e avisa o Dart, se o app está rodando. O Dart aplica a parada quando pega as anotações (`ShortcutsController.drain` → `stopTimer`), e o registro das sessões fica com o horário do toque.
  - O app guarda a sessão parada (`stoppedSession`). Assim, uma cópia antiga que chegue antes de o Dart aplicar a parada não recomeça a atividade.
- **Tocar fora do botão** abre `ishinydex://focus/<id>`, o modo foco da caçada.
- **Limites do iOS:** a atividade dura até 8 h ativa e 12 h na tela bloqueada. Depois disso o iOS a encerra, mas o cronômetro da caçada segue correndo no app. O `Info.plist` tem `NSSupportsLiveActivities`, e a pessoa pode desligar as Live Activities em Ajustes do iPhone.

### Busca do iPhone (Spotlight, #501)

Todas as formas do catálogo aparecem na busca do iPhone (puxar a tela inicial para baixo): o nome, o número ("0133" também acha) e como a forma está para você: "Caçada aberta: 842 encontros", "Tenho o shiny" ou "Falta na PersonalDex".

- **Tocar num resultado** abre o modo foco da caçada ativa da forma, se houver; senão, a espécie no Pokédex com a ficha da forma por cima.
- **O índice fica em dia sozinho:** o app manda a lista quando o catálogo, as formas que você tem, as caçadas ou o idioma mudam (com o app aberto). O lado nativo guarda um resumo (SHA-256) da última lista e só refaz o índice se ela mudou.
- **Como funciona:** `lib/features/spotlight/` monta as linhas; `ios/Runner/SpotlightBridge.swift` usa o Core Spotlight (`CSSearchableIndex`). O toque chega à cena como um `NSUserActivity` (`ShortcutsBridge.swift`), que vira o `form:<id>` das ações rápidas.
- Sem sprite no resultado: o iOS mostra o ícone do app. Baixar ~1.500 sprites só para o índice não compensa.

## Ícone do app

O ícone (identidade C · Clássico, #162: brilho vermelho de 4 pontas e um
ponto amarelo sobre o grafite, #26232A, o `theme_color` do manifest) é gerado por
[`tool/icon/generate_icons.py`](../tool/icon/generate_icons.py), que
sobrescreve todos os arquivos de uma vez:

```bash
pip install pillow          # uma vez
python3 tool/icon/generate_icons.py
```

| Arquivo | Uso | Detalhe |
|---|---|---|
| `web/icons/Icon-192.png` / `Icon-512.png` | Tela de Início do iPhone (`apple-touch-icon`) e PWA | Quadrado cheio: o iOS arredonda os cantos sozinho |
| `web/icons/Icon-maskable-*.png` | Android | Desenho a 80%: o Android recorta o ícone (círculo, gota...) e só a área central é garantida |
| `web/favicon.png` | Aba do navegador (16 px) | Só a estrela grande: as pequenas somem nesse tamanho |
| `ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png` | App nativo (.ipa) | Fundo **claro** (creme), para não confundir com o atalho na Tela de Início (#471); tamanhos lidos do `Contents.json`; sem transparência, a Apple recusa ícone com canal alfa |

O iPhone guarda o ícone quando o atalho é criado: para ver um ícone novo,
remova o atalho da Tela de Início e adicione de novo pelo Safari.
