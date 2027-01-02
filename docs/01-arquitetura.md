# Arquitetura

> **Desatualizado em parte:** desde a v2.0.0 o app não tem servidor (sem
> login, sem API; os dados ficam no aparelho, com sync opcional pelo
> Dropbox). Trechos sobre login, token, API, Docker e nginx descrevem o
> modelo antigo. A revisão está em
> [ishinydex#49](https://github.com/nunesvictor/ishinydex/issues/49).

## Visão geral

O código é organizado **por feature** (auth, personal_dex, specimens,
settings). Dentro de cada feature, ele se divide em **camadas**:

```
┌──────────────────────────────────────────────────────────────┐
│ presentation/   Telas e widgets (ConsumerWidget)             │
│                 leem providers com ref.watch                 │
├──────────────────────────────────────────────────────────────┤
│ *_providers.dart  Providers Riverpod: cache, estado, ações   │
├──────────────────────────────────────────────────────────────┤
│ domain/         Modelos (freezed) + interfaces de repositório │
│                 (sem Flutter, sem HTTP)                        │
├──────────────────────────────────────────────────────────────┤
│ data/           Implementações HTTP dos repositórios (Dio)    │
│ fake/           Implementação em memória (FakeBackend)        │
└──────────────────────────────────────────────────────────────┘
```

**Regra de dependência:** as camadas de cima conhecem as de baixo, nunca o
contrário. Uma tela nunca chama o Dio diretamente: ela pede dados a um provider,
que usa um **repositório**, que é uma interface. Por isso é possível:

- rodar o app inteiro sem backend (`USE_FAKE_API=true`);
- testar telas sem rede, trocando o repositório por um fake ou mock.

## Mapa das pastas

| Caminho | Responsabilidade |
| --- | --- |
| [lib/main.dart](../lib/main.dart) | Cria o `ProviderScope` e sobe o app |
| [lib/app.dart](../lib/app.dart) | `MaterialApp.router`: tema claro/escuro, idioma pt-BR, rotas |
| [lib/core/config/env.dart](../lib/core/config/env.dart) | Lê os `--dart-define` (`LOCAL_DATA`, `CATALOG_URL`, `EMBEDDED_CATALOG`, `DROPBOX_APP_KEY`, `APP_VERSION`…) |
| [lib/core/network/](../lib/core/network/) | `AppFailure` (os `Problem`s que a tela traduz) e `Paginated<T>`, no formato da antiga API, que o backend local mantém |
| [lib/core/router/app_router.dart](../lib/core/router/app_router.dart) | Rotas (`Routes`) e a entrada pelo último dex usado (`homeLocation`) |
| [lib/core/responsive/](../lib/core/responsive/) | `WindowSize` (breakpoints) e `AdaptiveShell` (NavigationBar/Rail, com Ajustes pela engrenagem no celular) |
| [lib/core/theme/app_theme.dart](../lib/core/theme/app_theme.dart) | Tema Material 3 |
| [lib/core/widgets/](../lib/core/widgets/) | `PokemonSprite` (imagem com fallback), `ProgressBadge`, views de loading/erro/vazio, diálogo de confirmação, `OriginMarkChip`/`OriginMarkIcon` (marca de origem), `ShinyIcon`/`AlphaIcon`/`GoIcon` (ícones do HOME com emoji de reserva), `SearchField` (busca em pílula), `MenuChip` (chip de filtro com menu) |
| [lib/core/utils/origin_mark.dart](../lib/core/utils/origin_mark.dart) | `OriginMark`: slug da API → nome e ícone da marca de origem (a regra fica no backend) |
| [assets/](../assets/) | Arquivos empacotados no app (`pubspec.yaml` → `flutter: assets:`); hoje, os ícones das marcas de origem (fonte em `assets/README.md`) |
| [lib/features/personal_dex/](../lib/features/personal_dex/) | Dexes, boxes, slots; depositar, editar e libertar (`SlotActions`); as últimas adições de cada dex (#447, `showRecentAdditions`), pela data do depósito (`Slot.depositedAt`) |
| [lib/features/specimens/](../lib/features/specimens/) | Inventário (aba Espécimes), seletor de specimens para depósito, formulário de cadastro/edição (`ChoiceSelect`: select digitável com sprites), cadastro de treinador |
| [lib/features/settings/](../lib/features/settings/) | Ajustes (seus dados e o sync, saves, shiny locks, idioma e tema) e "Sobre". No celular, abre pela engrenagem no topo de cada aba (`SettingsButton`, #448), sem lugar na barra |
| [lib/features/pokedex/](../lib/features/pokedex/) | Pokédex de consulta (aba Pokédex, #448): a lista nacional, por geração ou pela pokédex de cada jogo, com filtros e busca, e a ficha da espécie com as formas. Só lê o catálogo (`pokedexSpecies`, `gameDexLists`); "registrada" é ter alguma forma da espécie (`ownedFormsProvider`) |
| [lib/features/shiny_hunts/](../lib/features/shiny_hunts/) | Caçadas (aba Caçadas): contador, cronômetro, odds e o "Encontrei!" |
| [lib/features/moves/](../lib/features/moves/) | Golpes de cada forma em cada jogo e a busca de golpes, do arquivo dos golpes (`MovesGate`) |
| [lib/features/hunt_guide/](../lib/features/hunt_guide/) | "Como caçar" (#476), uma aba da ficha da forma: por jogo, os métodos de caça que valem para ela (`huntMethods` do catálogo, por Pokémon e versão), com as odds e os lugares. Os lugares vêm do arquivo dos encontros (`encountersFile`), baixado só quando a aba abre, pelas mesmas fontes dos golpes. Os mesmos `huntMethods` filtram os métodos do "Começar caçada", o backend local recusa um método que não vale (`Problem.methodNotForForm`), e a caçada antiga com um método que deixou de valer ganha um aviso no cartão |
| [lib/features/sync/](../lib/features/sync/) | Sync opcional com o Dropbox (`SyncController`). No app do iPhone, também em segundo plano (#500): ao ir para o fundo, o app pede ao iOS uma `BGAppRefreshTask` (`BackgroundSyncBridge.swift`), e quando o iOS o acorda, o `SyncLifecycle` roda o `syncInBackground` pelo canal `ishinydex/background_sync` e guarda o horário, que aparece em Ajustes → Sincronização. O iOS decide quando (pode demorar horas, ou não rodar) |
| [lib/features/catalog/](../lib/features/catalog/) | Pacote do catálogo (`catalog.json`, gerado pelo backend): `Catalog` monta `FormRef`, `FormDetail`, opções e versões a partir dele, com as regras da API, e diz em que pokédex de cada jogo do HOME uma espécie está e em que versões dá para caçá-la (`pokedexesOf`, `huntableVersions`: exclusivos de versão e formas lançadas depois do jogo ficam de fora); carregado na inicialização com `CATALOG_URL` (`catalogOverrides`) |
| [lib/features/local/](../lib/features/local/) | Modo local (`LOCAL_DATA`): o arquivo de dados (`LocalStore`, hoje no schema 10, que trouxe os encontros únicos gastos em cada save (#458); com `updatedAt` por registro e marcas de exclusão, nascidos por comparação a cada gravação; as marcas somem quando todos os aparelhos do sync já as receberam, pelas datas em `devices` e `arrived`, ou depois de 6 meses sem Dropbox), o armazenamento (`shared_preferences`) e o `SaveScheduler`. O backend é o `FakeBackend.local`, com as mesmas regras da API |
| [lib/features/teams/](../lib/features/teams/) | Team builder (aba Times, #231): times de até 6 presos a um jogo (`Team`, `TeamMember`), as regras dos stats e da exportação para o Showdown (`team_rules.dart`), a lista, o time (com o membro ao lado fora do compacto) e o editor do membro (`MemberEditor`); os golpes vêm do arquivo dos golpes (`MovesGate`) e os itens, do catálogo (`heldItemsIn`). Os times são o registro `teams` do arquivo de dados (schema 6). A sinergia (#374, `synergy.dart`) dá a nota de 0 a 100 (defesa 40, ataque 30, equilíbrio 30) com cada desconto, o Tera membro a membro e as sugestões de golpes e formas; a tela é a `SynergyPage`, aberta pelo cartão no time |
| [lib/features/shortcuts/](../lib/features/shortcuts/) | Atalhos, Siri e ações rápidas do app do iPhone (#494, #498), e o cronômetro da Live Activity (#496): a cópia que o lado nativo usa com o app fechado e as anotações que ele deixa (ver [04-ios-e-pwa.md](04-ios-e-pwa.md)) |
| [lib/features/spotlight/](../lib/features/spotlight/) | A busca do iPhone (#501): o `SpotlightLifecycle` monta uma linha por forma do catálogo ("#0133 · Caçada aberta: 842 encontros", "Tenho o shiny", "Falta na PersonalDex") e manda a lista pelo canal `ishinydex/spotlight` quando ela muda; o `SpotlightBridge.swift` só refaz o índice se a lista for outra. O toque volta como `form:<id>` pelo caminho das ações rápidas (`OpenForm`) |
| [lib/features/shiny_locks/](../lib/features/shiny_locks/) | Cadastro de shiny locks (Ajustes → Shiny locks): lista, criar, editar e apagar (`ShinyLockActions`) |
| [lib/fake/fake_backend.dart](../lib/fake/fake_backend.dart) | O backend local: as regras de negócio, sobre os dados do aparelho (ou os de exemplo, na demonstração) |

## O caminho de um dado: da API até a tela

Exemplo: abrir um dex e ver a primeira box.

```
DexDetailPage.build
  └─ ref.watch(boxesProvider(dexId))                 ← personal_dex_providers.dart
       └─ ref.watch(personalDexRepositoryProvider)   ← escolhe HTTP ou fake pelo Env
            └─ HttpPersonalDexRepository.fetchBoxes  ← data/http_personal_dex_repository.dart
                 └─ dio.get('personal-dexes/1/boxes/')
                      └─ AuthInterceptor adiciona "Authorization: Token ..."
                 └─ BoxSummary.fromJson(...)         ← domain/models.dart (freezed)
  └─ boxes.when(data: ..., loading: ..., error: ...)
       └─ BoxView → ref.watch(slotsProvider((dexId, boxId))) → BoxGrid → SlotTile
```

1. A tela **observa** um provider. Na primeira vez, o provider está carregando
   e a tela mostra `LoadingView`.
2. O provider chama o repositório, que faz a requisição e converte o JSON em
   modelos.
3. Quando o `Future` completa, o provider emite `AsyncData` e a tela é
   reconstruída com os dados.
4. Se der erro, o repositório lança uma `AppFailure`
   ([app_failure.dart](../lib/core/network/app_failure.dart)). O provider
   emite `AsyncError`, a tela mostra `ErrorView` com a mensagem e um botão
   que chama `ref.invalidate(...)`.

## O fluxo de depósito

```
SlotTile (toque) ─► DexDetailPage guarda _selectedSlotId
                    └─ SlotDetailPanel ("Depositar")
                         └─ showDepositFlow()                 ← specimens/presentation/deposit_flow.dart
                              ├─ compacto: bottom sheet / demais: Dialog
                              └─ DepositPicker
                                   ├─ ref.watch(availableSpecimensProvider(formId))
                                   │    → GET /specimens/?form_id=&available=true
                                   ├─ sortForDeposit(): shiny primeiro em dex shiny
                                   ├─ shininess diferente do dex? → confirmação
                                   ├─ "Cadastrar novo" → SpecimenFormPage → POST /specimens/
                                   └─ SlotActions.deposit()   ← personal_dex_providers.dart
                                        → POST /slots/{id}/deposit/
                                        → invalida slots, boxes, dex e lista
                                        → telas atualizam sozinhas
```

Regras de negócio que vêm do backend e que o app trata:

- **Forma diferente** ou **specimen já depositado em outro slot**: a API
  responde 400 com `{"specimen_id": [...]}`. O `DepositPicker` mostra a
  mensagem e recarrega a lista.
- **Slot sem forma**: 400 com `{"non_field_errors": [...]}`. O app nem oferece
  o botão, porque slots livres não são clicáveis.
- **Slot registrado** não oferece depósito: as ações são as do próximo
  tópico.
- **Token inválido/expirado**: 401 faz o `AuthInterceptor` chamar
  `AuthController.expire()`, e o router leva de volta ao login.

## Painel do slot e detalhe do espécime

O painel do slot
([slot_detail_panel.dart](../lib/features/personal_dex/presentation/widgets/slot_detail_panel.dart))
e o detalhe do espécime no inventário
([specimen_detail.dart](../lib/features/specimens/presentation/specimen_detail.dart))
seguem o mesmo padrão, para as ações não empilharem botões:

- **Barra fixa no rodapé** (`DetailActionBar`, em
  [action_sheet.dart](../lib/core/widgets/action_sheet.dart)): só a ação
  principal (Depositar num slot faltante; Editar espécime num registrado) e
  **⋯ Mais ações**. O conteúdo rola por cima dela.
- **Mais ações** abre uma folha de ações (`showActionSheet`, padrão do iOS):
  Ver no dex (inventário), Enviar para jogo ou Trazer de volta ao HOME
  (`locationAction`), Retirar do slot e, separada e em vermelho, Libertar.
  Ações novas entram ali sem a tela crescer.
- **Corpo comum** (`DetailBody`, em
  [detail_body.dart](../lib/features/personal_dex/presentation/widgets/detail_body.dart)):
  compacto como o resumo do HOME (v2.8.0, #207), para o caso comum caber
  sem rolar no iPhone. O cabeçalho fica em linha: o sprite à esquerda e, à
  direita, o nome, as linhas da forma, os tipos e as etiquetas (situação,
  marca de origem e idioma, este com a sigla do HOME, como "ENG", e o nome
  completo no toque e no leitor de tela). Embaixo vêm as abas. O que muda
  entre o slot e o espécime vem por parâmetro: a posição na caixa (só no
  slot), as etiquetas de situação (Registrado/Faltante ×
  Depositado/Disponível), os campos (OT, captura e observação) e a
  navegação da aba Espécie. As ações ficam com cada tela.
- **Abas** (`FormInfoTabs`): o resumo ("Espécime"; "Forma" num slot
  faltante ou na ficha) e **Espécie**. A altura fica a da aba aberta, e não a
  soma de tudo.
  - **Resumo:** as habilidades (a do espécime destacada), os campos em duas
    colunas (`FieldGrid`; a observação em largura total, com até 2 linhas e
    "ver mais"), o cartão **Status base** (`StatsCard`) e o rodapé (local,
    Champions e registro da caçada). Como na tela de resumo dos jogos, o
    hexágono (`BaseStatsChart`, no modo `compact`, com a natureza, o total e
    o EV ao lado) fica junto dos dados:
    desenhado com `CustomPainter` (HP no topo e, no sentido horário, Ataque,
    Defesa, Velocidade, Def. Esp. e Atq. Esp.), com escala fixa até 200, o
    total e o EV. A natureza do espécime pinta os stats que muda, e ao lado
    do hexágono fica só o nome dela (#338), também nas neutras (#350): sem
    nada marcado, o gráfico já diz que ela não muda nada. Sem status, não há
    hexágono, e o efeito aparece por extenso, com "(neutra)" nas neutras.
  - **Espécie**: no topo, `SpeciesInfo`: linha evolutiva e outras formas (Mega,
    Gigantamax, regionais) com sprite, e uma grade com gênero, taxa de
    captura, ciclos de ovo, estreia, altura e peso. No dex, tocar numa forma
    leva ao slot dela (`formSlotsProvider` →
    `GET /slots/?personal_dex=&form=`), e a que não está no dex fica
    esmaecida. No inventário não há dex nem slot: tocar abre a **ficha da
    forma** (`showFormSheet`, em
    [form_sheet.dart](../lib/features/personal_dex/presentation/widgets/form_sheet.dart)),
    um bottom sheet só de leitura com as mesmas abas; tocar em outra forma
    troca a ficha, sem empilhar sheets, e a aba aberta continua.
    Na **Pokédex dos jogos** (#322), cada linha traz o jogo e a entrada na
    pokédex, e o estado de cada versão fica no ícone (`PokedexGameIcon`):
    colorido com save, cinza sem save, um contorno tracejado quando a forma
    não aparece na versão (exclusiva da outra) e um cadeado no canto quando
    há shiny lock. Tocar no ícone mostra tudo por extenso, que também é o
    rótulo do leitor de tela. Uma legenda de uma linha fica embaixo.
    Um jogo que só aceita a forma pelo HOME, por ovo (`homeEggs` do
    catálogo, #314: o Phione no Scarlet/Violet), entra na lista sem entrada
    de pokédex e com "Pelo HOME, por ovo". Nele, a forma conta como caçável,
    mas só pelos métodos de ovo (`Catalog.shinyMethodsFor(formId:)`).
    **Encontro único por save** (#458; `uniqueEncounters` do catálogo,
    `Catalog.isUniqueEncounter`): os lendários do Ultra Wormhole no USUM
    aparecem uma vez por save. O ícone ganha um selo "1" laranja
    (`UniqueBadge`), a linha diz "encontro único por save" e cada save
    daquela versão tem um switch "Já encontrei em ..." (`Save.usedEncounters`,
    schema 10). A versão sai das caçadas da forma quando todos os seus saves
    já gastaram o encontro; sem save da versão, nada muda. Ao começar uma
    caçada, o save gasto aparece desabilitado e um save ainda livre mostra
    um aviso com o atalho "Já encontrei neste save".
    Entre "Pokédex dos jogos" e a grade de dados, **Tipos em batalha**
    (`TypeMatchupsCard`, #230; posição da #274, pelo `beforeFacts` do
    `SpeciesInfo`): as fraquezas pelos tipos da forma (4×, 2×, ½×, ¼×,
    0×) e contra o que o STAB acerta 2×, pela tabela da geração 6
    ([`type_chart.dart`](../lib/core/utils/type_chart.dart), constantes do
    frontend). Fica aqui, e não no Resumo, para o detalhe do espécime caber
    sem rolar no iPhone. Os tipos aparecem em todo lugar com o mesmo
    `TypeChip` (ícone do HOME e nome).
  - Os dados vêm do detalhe da forma (`formDetailProvider` →
    `GET /forms/{id}/`), com carregamento e erro contidos na aba.

Na tela larga do inventário, o botão flutuante "Novo espécime" fica embaixo
da lista (à esquerda), para não cobrir a barra do detalhe.

## Editar, libertar e retirar

- **Editar espécime:** abre o `SpecimenFormPage` com `specimenId`. Ele
  carrega o specimen (`specimenProvider` → `GET /specimens/{id}/`), preenche
  o formulário com `SpecimenDraft.fromSpecimen` e salva com
  `PATCH /specimens/{id}/` (`toUpdateJson`: sem `form`, que o backend não
  deixa mudar). Depois, `SlotActions.specimenEdited` invalida o specimen e o
  slot. O formulário abre no navigator raiz, para cobrir a `NavigationBar`.
- **Libertar:** botão com a cor de erro e ícone de alerta, mais um diálogo
  destrutivo ("não pode ser desfeita"). `SlotActions.release` chama
  `DELETE /specimens/{id}/`: o cadastro é apagado e o slot fica faltante.

- **Retirar do slot:** tira o espécime do slot sem apagá-lo
  (`SlotActions.withdraw` → `POST /slots/{id}/withdraw/`): ele volta ao
  inventário como disponível, e o slot fica faltante. Como nada é apagado,
  não há confirmação; a mensagem tem **Desfazer**, que deposita de novo no
  mesmo slot.

## Depositar automaticamente

Menu ⋮ do dex → **Depositar automaticamente**
([auto_deposit_sheet.dart](../lib/features/personal_dex/presentation/widgets/auto_deposit_sheet.dart)):
espécimes do inventário que estão sem slot vão para os slots vazios do dex
(`POST /personal-dexes/{id}/link-specimens/`, a mesma regra do comando
`link_specimens` do backend). A folha mostra antes a prévia
(`linkPreviewProvider`, com `dry_run`): quantos e onde, com o selo "Não
shiny" nas exceções de um shiny dex, e a opção **Só espécimes shiny**
(`strict`). "Depositar N" confirma e recarrega boxes, contagens e caçadas
(`SlotActions.linkSpecimens`).

## Data de captura

- **Formato:** sempre o do idioma do app (pt-BR: `dd/mm/aaaa`), o mesmo do
  seletor de data
  ([`CaptureDatePattern`](../lib/features/settings/settings_providers.dart)).
  Até a v2.7 os Ajustes deixavam escolher o formato do HOME (`mm/dd/aaaa`);
  a opção saiu na v2.8.0 (#208), pensando na internacionalização.
- **PC** (`isDesktopPlatform`): o formulário usa o
  [`CaptureDateField`](../lib/features/specimens/presentation/widgets/capture_date_field.dart),
  digitável, com leitura estrita pelo `CaptureDatePattern`.
  - Erros "Data inválida (formato)" e "Data no futuro"; enquanto houver erro,
    não dá para salvar.
  - O botão de calendário também preenche o campo.
- **Celular:** tocar abre o calendário, e a data aparece no formato do idioma.
- **Onde vale:** só no formulário. O detalhe e o seletor de depósito
  continuam em `dd/mm/aaaa`.

## Autenticação

- [`AuthController`](../lib/features/auth/auth_providers.dart) é um
  `AsyncNotifier<String?>`: o valor é o token, ou `null` se deslogado.
- O token é salvo por um `TokenStorage`
  ([token_storage.dart](../lib/features/auth/data/token_storage.dart)),
  escolhido por `createTokenStorage`:
  - **web**: `PrefsTokenStorage` (`localStorage`). O `flutter_secure_storage`
    da web depende de WebCrypto, que não existe em HTTP fora de `localhost`, e
    o app é acessado pelo IP da rede (guia de deploy local, removido na v2.0.0);
  - **iOS**: `SecureTokenStorage` (Keychain).
- O `dioProvider` lê o token do `AuthController` a cada requisição.

## Escolha do PersonalDex

Um usuário pode ter vários dexes.

- **Criar pelo app:** "Novo PersonalDex" na lista abre o
  [`NewDexPage`](../lib/features/personal_dex/presentation/new_dex_page.dart).
  - **Padrão:** o mesmo conjunto de formas do comando `create_personal_dex`,
    com as regras explicadas na tela. Tem as opções "Dex shiny" e "Nova box a
    cada geração".
  - **Resumo antes de criar:** `GET /personal-dexes/preview/` diz quantas formas,
    quantas boxes, a partir de qual box e quantas boxes novas seriam criadas
    no fim (`boxesToCreate`; `firstBox` nulo = dex todo em boxes novas). Sem
    espaço nem criando boxes (limite de 300 do HOME, `homeMaxBoxes`), o botão
    fica desabilitado.
  - **Criação:** `POST /personal-dexes/` instala o esquema na primeira sequência
    de boxes livres (ou completa a do fim com boxes novas), e o app abre o dex
    novo.
  - **Personalizado:** aparece como "em breve". Chama `openCustomDexFlow`, que
    hoje só avisa e é o ponto a substituir quando esse fluxo for definido.

- **Editar e apagar:** o menu "⋮" da barra do dex (`DexMenu`) tem "Editar dex"
  (nome e "Dex shiny"; "nova box a cada geração" não muda, o esquema já está
  nas boxes) e "Apagar dex", com confirmação. Apagar libera os slots, mantém
  os espécimes no inventário (disponíveis) e volta para a lista. Fica num
  menu porque a barra já está cheia no celular. O `DexActions` invalida o que
  mostra o dex (e, ao apagar, o inventário); o "último dex" salvo não precisa
  ser limpo: `resolveHomeDexId` ignora um dex que não existe mais.

- **Último dex lembrado:** ao abrir um dex, a `DexDetailPage` grava o id num
  `LastDexStorage`
  ([last_dex_storage.dart](../lib/features/personal_dex/data/last_dex_storage.dart)),
  via `shared_preferences`. Não é dado sensível, então web e iOS usam o
  mesmo storage.
- **Abertura do app:** ao sair do login/splash, o `redirect` do router chama
  `homeLocation` → `resolveHomeDexId`: abre o último dex, se ele ainda
  existir; senão abre o único dex, se só houver um; senão mostra a lista.
  Se a API falhar, também cai na lista, que mostra o erro com "Tentar
  novamente".
- **Troca rápida:** o título do AppBar do dex é um
  [`DexSwitcher`](../lib/features/personal_dex/presentation/widgets/dex_switcher.dart)
  (`MenuAnchor`) com os outros dexes e o progresso de cada um, além de "Ver
  todos", que volta para a lista.
- A `DexListPage` continua sendo o lugar central dos dexes; é lá que vai
  entrar a criação de PersonalDex pelo app.

## Busca no dex

A busca (`GET /slots/?personal_dex=&search=`, com debounce) não fica num
diálogo: o Safari do iOS só abre o teclado com um toque no próprio campo (ver
`02-conceitos-flutter.md`). Como a tela inicial do iPhone, ela é uma pílula
"Buscar"
([`SlotSearchPill`](../lib/features/personal_dex/presentation/widgets/slot_search.dart))
16 px abaixo da grade da box, em todos os tamanhos de tela (nas telas maiores,
centralizada na coluna da grade). O conjunto grade + pílula fica centralizado
no espaço livre. A posição vem do tamanho da grade (`boxGridSize`, o mesmo
cálculo do `BoxGrid`): a área das boxes marca o lugar, e a página o mede
depois do layout.

A pílula é o próprio campo. Ao ganhar o foco, ela anima até o topo com um
`AnimatedPositioned` e vira a barra de busca (no celular, na largura da tela;
nas telas maiores, até 560 px, centralizada), a AppBar recolhe e os resultados
(`SlotSearchResults`) abrem por trás. O campo nunca é recriado, só muda de
lugar, então o foco e o teclado continuam durante a animação. Ativa, a busca
mostra "Cancelar", que leva a pílula de volta. O "x" do campo (como no
inventário) apaga o texto e mantém o foco, para buscar outra coisa.

Os resultados vêm por relevância (nome exato, depois os que começam com o
texto, depois os que só o contêm: "mew" mostra Mew antes de Mewtwo), e o
primeiro vem destacado. **Enter** (ou "Buscar" no teclado do celular) abre o
destacado, como um toque. Ele usa o texto do campo na hora, sem esperar o
debounce: se a lista ainda não chegou, a página marca "abrir quando chegar"
(`onReady` de `SlotSearchResults`, chamado depois do quadro, porque abrir muda
a tela). No PC, **↑/↓** movem o destaque (um `CallbackShortcuts` em volta do
campo pega as setas antes dos atalhos do texto, então o foco fica no campo),
o mouse também destaca, **Esc** cancela e uma linha embaixo da lista mostra os
atalhos. No celular, o destacado leva a etiqueta "Buscar abre".

Escolher um resultado fecha a busca, leva à box do slot e o seleciona; no
compacto, também abre o bottom sheet. O `PageView` ignora o `onPageChanged` da
página atual, para o pulo programático não limpar a seleção.

## AppBar do dex

Só o essencial, para o nome do dex caber no celular: o título
([`DexSwitcher`](../lib/features/personal_dex/presentation/widgets/dex_switcher.dart))
com o progresso do dex embaixo ("20 de 30 registrados · 66%"), o ícone de
Caçadas (só em shiny dex), "Destacar faltantes" e o menu ⋮
([`DexMenu`](../lib/features/personal_dex/presentation/widgets/dex_menu.dart)):
Progresso por geração, Editar dex e Apagar dex. "Destacar faltantes" é um
filtro da visualização e ganha fundo quando está ativo.

## Progresso por geração

"Progresso por geração", no menu ⋮ do dex, abre o
[`GenerationProgressView`](../lib/features/personal_dex/presentation/widgets/generation_progress.dart)
(`GET /personal-dexes/{id}/generations/`): uma linha por geração com
registrados/total e "Faltam N". O
`generationsProvider` é invalidado junto com as outras contagens em
`SlotActions`.

A geração de cada slot é a da **forma**, e não a da espécie (#343): o
Raticate de Alola conta na geração VII, porque estreou no Sun/Moon. O
catálogo diz isso pelo grupo de versões da forma (`versionGroup` →
`versionGroups[].generation`, em `Catalog.formGeneration`). Sem catálogo,
vale a geração da espécie, pelo número nacional. A mesma regra vale no filtro
Geração da aba Faltam e no do inventário. Assim, uma forma regional que falta
não impede a geração da espécie de chegar a 100%. Tocar numa geração leva à
box da primeira **espécie** dela: num dex na ordem nacional, o Raticate de
Alola fica na HOME 1, mas a geração VII leva à box do Rowlet. Num dex sem
nenhuma espécie da geração, leva à box da primeira forma dela.

## Caçadas

A [`HuntsPage`](../lib/features/personal_dex/presentation/hunts_page.dart) é
um destino próprio da barra de navegação (rota `/hunts`, #246): as abas
**Ativas** e **Pausadas** não dependem de dex, então quem só caça usa o app
sem criar nenhum. A aba **Faltam** precisa de um shiny dex:

- sem nenhum, mostra o que ele daria e o botão "Criar shiny dex";
- com um, usa esse; com mais de um, um seletor no topo, lembrado no
  `LastDexStorage.readHunts` (à parte do último dex aberto);
- `/hunts?dex={id}` escolhe o dex, e `&tab=active` abre em Ativas. O atalho
  do painel do slot usa isso (o ícone no AppBar do dex saiu na #264: a barra
  de navegação já leva a Caçadas). A rota antiga, `/dexes/{id}/hunts`,
  redireciona para cá;
- tocar num item empilha o dex dentro da própria aba (`/hunts/dex/{id}`),
  para o voltar retornar à lista com os filtros.

As abas ficam na ordem **Ativas · Faltam · Pausadas · Concluídas** (#279, #297). Sem o
`&tab=active`, a tela abre em Ativas quando há caçada em andamento e, sem
nenhuma, em Faltam. Começar uma caçada no Faltam e retomar uma pausada levam
a Ativas. Na retomada, o `resumedHuntProvider` põe o cartão no topo, com um
contorno que some em 2 s.

**Modo foco** (#465, `hunt_focus_page.dart`): a caçada sozinha na tela, no
mesmo `HuntCard` com `focus: true`, aberta pelo navegador de cima (cobre a
barra de navegação). Desde a #467, depois do teste no iPhone, o pé dele é
outro:
- o número grande no centro, com a unidade e a cadeia embaixo;
- o +1 largo (96 de altura) ao lado do −1;
- o sinal do toque: o número cresce 8% e volta, e o "+1" sobe e some;
- o tique curto do sistema (`HapticFeedback.selectionClick`; no navegador,
  nada) a cada +1 e −1;
- no cronômetro, o tempo grande e Iniciar/Parar largo.

Na v4 (#478), o modo foco deixou de ser o cartão esticado: o `HuntCard`
com `focus: true` monta outro layout (`_focusLayout`), com o que importa
durante a caçada:
- o sprite grande, o shiny primeiro, e tocar
  alterna com o normal ali mesmo (`_FocusSprite`, com a etiqueta embaixo);
- o nome e o objetivo, pequenos; tocar abre os **detalhes**
  (`showHuntDetails`): jogo, método, save, data, HOME (`HuntIdentity`, o
  mesmo bloco do cartão) e as odds completas, com a barra e o "Quebrou";
- um painel de duas linhas: a chance, a cadeia, o múltiplo e o "Quebrou"
  (`HuntOddsPanel(compact: true)`), e o ritmo com a próxima marca e os
  encontros que faltam até ela (#477);
- o contador e os botões embaixo, como na v3.

O menu ••• sai do cartão e vai para a barra (Encontrei!, Detalhes, Intervalo
no +1, Editar, Pausar). O menu usa o `surfaceContainerHighest` (#483): no
tema escuro, o Material 3 marca a altura pela cor, e o tom padrão do menu é o
mesmo do quadro do sprite, que fica atrás dele. O item do intervalo segue a
coluna de ícones dos outros, com uma linha de explicação e a chave à
direita; o aviso dos dois aparelhos fica na dica. O sprite fica com a altura que sobra da tela
(`_spriteSize`, na página). Deitado, é a mesma tela, rolando: um layout
próprio (#474) foi tentado e deixado de lado.

**Intervalo no +1** (#473): uma escolha do aparelho, para todas as caçadas,
guardada como o tema (`HuntCooldownStorage` no `shared_preferences`,
`huntCooldownProvider`). Desligada por padrão: quem caça em dois aparelhos
precisa de toques seguidos. Ligada, cada +1 do modo foco bloqueia o botão
por 0,5 s (`HuntCooldown.duration`), com uma faixa enchendo por cima dele
(um `AnimationController` no estado do cartão); o −1 segue livre.

**Passo do +1** (#509): um campo da caçada (`ShinyHunt.step`, padrão 1, de 1
a 5 na tela), gravado no registro só quando não é 1. Cada toque soma o passo
(o botão mostra "+2"), e o −1 tira o mesmo tanto, parando no 0. Por dentro, o
`advanced` anda encontro a encontro, então a cadeia e as odds acumuladas ficam
iguais às de dois +1 seguidos. O passo vai no snapshot dos Atalhos e do widget
(`step`), e o lado nativo multiplica o toque por ele. Escolhe-se no formulário
da caçada e no modo foco (menu ••• e o selo "Passo N", que só aparece quando o
passo não é 1).

**Registro das sessões** (#508): cada mudança de contagem e cada início e
parada do cronômetro de uma caçada aberta ficam no tipo de registro
`huntLogs`, um por caçada e por dia (`{hunt, day, events}`, com cada ação
como `[segundos desde 0h, valor]` e o cronômetro como `[…, 0, 1]` ou `[…, 0,
2]`). Um registro por ação ficaria umas dez vezes maior, porque cada registro
do arquivo carrega id e `updatedAt`. Quem anota é o `saveShinyHunt` do
backend local, comparando a caçada com a anterior, no horário `at` (o do
toque, nos Atalhos; sem ele, agora); criar uma caçada com contagem não conta,
porque é história de antes. O `HuntStats` (`domain/hunt_log.dart`) faz as
contas: uma sessão é um bloco de toques sem pausa maior que 30 min, e o tempo
dela vai do primeiro ao último toque, mais o intervalo médio (o último
encontro também levou tempo). Os detalhes da caçada mostram o resumo
(`HuntSessionsPanel`), e o "Encontrei!" grava no `HuntRecord` do espécime o
tempo ativo, as sessões e a contagem por dia (`perDay`), que o card mostra
como texto (`HuntSummary`) no idioma da tela. Apagar a caçada apaga o
registro, e um registro de caçada que não existe mais sai ao carregar. Limite
do sync: ele junta por registro, então dois aparelhos que contam a mesma
caçada no mesmo dia ficam com o registro do último a sincronizar (a contagem
da caçada não se perde). Pelo arquivo novo, o schema foi para 11.

**Ordem das caçadas** (#514): o `fetchShinyHunts` devolve da última
atividade para a mais antiga (o último toque do registro, o cronômetro, a
pausa ou o início; no empate, a mais nova). A lista Em andamento, o widget
e os Atalhos leem essa mesma lista, então ficam na mesma ordem; na lista, o
cronômetro rodando e a caçada retomada continuam no topo.

No PWA, o navegador solta a tela acesa quando o app vai para o fundo, e o
`wakelock_plus` (o NoSleep.js por baixo) não a pede de volta: ele esquece que
tinha uma. Por isso, a tela de foco ouve a volta ao app
(`AppLifecycleListener.onResume`) e pede de novo (#467).

O ritmo da sessão (`HuntPace`) também ouve a ida e a volta (#479):
- fora do app por mais de 5 minutos, a sessão acaba;
- fora por menos, o tempo fora não conta;
- mais de 5 minutos sem +1 com o app aberto também encerram a sessão.

Nos dois casos de sessão encerrada, o ritmo volta a "medindo…" até o próximo
+1 juntar passos de novo. Abre pelo item "Modo foco" do menu ••• do cartão ou tocando
no nome e no jogo. Enquanto ela está aberta, a tela fica acesa
(`core/platform/screen_awake.dart`, sobre o `wakelock_plus`), com o selo
"Tela acesa" no topo quando o aparelho atendeu. A caçada vem da lista: quando
ela sai das ativas (Encontrei!, Pausar), a tela fecha ao voltar a ser a de
cima, para o cadastro e o card do "Encontrei!" abrirem por cima dela.

O painel de ritmo (`HuntPacePanel`, `domain/hunt_pace.dart`) mede os encontros
por hora só na sessão, em memória: o relógio começa no primeiro +1 depois de
abrir, e a contagem abaixo do começo ou um salto grande (a contagem digitada)
o fazem esperar o próximo +1. Com o ritmo, mostra a próxima marca inteira das
odds, com os encontros que faltam e o tempo nesse ritmo (`nextOddsMarks`): cada encontro soma −ln(1 − p) no
múltiplo, com a cadeia e o Search Level andando como no +1. No cronômetro, não
há ritmo.

A aba **Concluídas** (#297, `completed_hunts.dart`) é o histórico das
caçadas: os espécimes com registro de caçada (`SpecimenQuery.huntsOnly`),
dos capturados mais recentes aos mais antigos, com os sem data no fim. Ela
não tem registro próprio, porque lê os espécimes. O `completedHuntsProvider`
traz todas, sem filtro, e serve ao número da aba e às opções dos filtros.
Jogo usa a mesma folha das Faltam (`showGamePicker`), com os jogos do OT
(`otVersions`). Método aceita vários (`huntMethods`). Tocar num item abre o
espécime, e o botão à direita abre o card da caçada.

**Caçar pela pré-evolução** (#315): na folha "Começar caçada", a seção
"Caçar" lista a própria forma, que é o padrão, e as pré-evoluções
(`preEvolutionsProvider`). Escolhida uma pré-evolução, a caçada guarda o
objetivo (`ShinyHunt.goal`), e os saves e os métodos seguem a forma caçada.
O cartão mostra "para Silvally", e o selo de caçada em andamento vale também
no slot do objetivo (`ShinyHunt.aims`). No "Encontrei!", com objetivo, o app
pergunta em que forma o Pokémon está agora e abre o cadastro nela. O registro
guarda a forma caçada quando ela é outra (`HuntRecord.huntedForm`): "caçado
como Poipole" no detalhe, na aba Concluídas e no card. No registro direto, o
campo "Forma caçada" só aparece em formas com pré-evolução. Os dois campos
são novos e opcionais no arquivo de dados.

O seletor é um `TabBar` com um `TabBarView`, e deslizar troca a aba (#272).
Cada aba fica viva (`AutomaticKeepAliveClientMixin`), então os filtros, a
busca e a rolagem continuam ao voltar. O `HuntsTabBar` mede o texto de cada
aba, com o número num selo, e divide a sobra entre elas. Quando nem assim
cabe, por exemplo com texto aumentado, a fileira rola para o lado. Com
"reduzir movimento", tocar numa aba troca sem animação.

O Faltam lista o que ainda falta caçar no dex, na ordem das boxes. Dois grupos de filtros no
[`HuntQuery`](../lib/features/personal_dex/domain/models.dart):

- **Motivos** (somados com OU), sempre à vista em chips: sem shiny (vazio ou
  espécime não shiny), sem alfa, shiny do GO e pokébola fora das escolhidas.
  O último motivo marcado não pode sair, porque sem motivo a lista fica vazia.
- **Sem shiny alfa** (#280, #348): a forma pode ser alfa em algum jogo
  (`alphaForms` do catálogo, `Catalog.alphaVersions`) e o slot não tem um
  espécime alfa **e** shiny. Um alfa que não é shiny também entra, e o item
  mostra só o ícone de não shiny; nos outros, o α. Vem
  desligado e, assim, um shiny que não é alfa conta como completo. Num item que
  entra só por ele, onde caçar são os jogos com alfa. Com o filtro Jogo, só
  conta o jogo em que a forma pode ser alfa. Sem a chave no catálogo, o
  motivo some do menu.
- **Escopo** (combinado com E), na folha "Filtros": categoria (lendário,
  mítico, Ultra Beast, bebê, comum), geração, tipo (qualquer um) e "Shiny
  locked" (#341), com três opções: Sem (o padrão), Com e Só shiny locked.
  As formas sem shiny (lock "Shiny locked" ativo) e os jogos em que a forma é
  travada ficam fora por padrão. "Só shiny locked" mostra o que impede o dex
  de chegar a 100%: essas linhas dizem qual lock as esconde e não têm
  "Começar caçada". Quando há alguma escondida, a linha da contagem ganha o
  atalho "9 shiny locked", que liga esse filtro. A mesma parte aparece na
  lista de dex e no progresso por geração ("Faltam 123 · 9 shiny locked"), só
  em shiny dex (`PersonalDex.locked`, `GenerationProgress.locked`).
- **Caçados sem depósito** (#475): um shiny nos Espécimes que não está em
  nenhuma box, cuja casa no dex ainda falta o shiny (vazia ou com o normal).
  Na prática a caçada já acabou e só falta o depósito, então essas casas
  saem da lista por padrão (`HuntQuery.withPending` desligado). No lugar
  delas aparece um aviso no topo, "2 esperando depósito", com os nomes e
  "Depositar", que abre a folha "Esperando depósito": cada caçado, a casa de
  destino e, se a casa tem o normal, o aviso de que ele volta aos Espécimes;
  embaixo, "Depositar os N". A opção "Mostrar os caçados sem depósito", no
  menu Situação, põe essas casas de volta na lista com a marca "Caçado ·
  falta depositar" e o botão Depositar no lugar do de caçar (`Hunt.pending`).
  O backend local decide: `fetchPendingDeposits` casa cada casa com o shiny
  livre da forma que melhor serve, um shiny para uma casa só. Desde a
  #488, conta também a casa ocupada: o shiny livre espera depósito quando
  resolve algum motivo marcado sem criar outro (o shiny do GO, a bola fora
  das aceitas, o alfa). Se o depósito resolve tudo, a casa sai da lista;
  se sobra um motivo, ela fica, com a marca e o Depositar. Casa sem
  motivo não entra, para os shinies repetidos não ficarem pendentes. No "Encontrei!", a
  folha "Shiny registrado!" pergunta "Depositar agora?"
  (`HuntDepositOffer`, com as casas de `fetchDepositTargets`: em cada shiny
  dex, a primeira que falta o shiny ou, sem ela, a primeira da forma, para
  trocar por um shiny melhor, #488). Com dois dex, vem marcado o da aba
  Caçadas. Depois de depositar, "Desfazer" devolve o normal que estava na
  casa, ou a deixa vazia.

A lista é agrupada pela box do dex (#282). O `fetchHuntBoxes` devolve as
boxes com itens no filtro, na mesma ordem da lista paginada, com a contagem e
o mapa dos 30 slots (`HuntCell`: na lista, fora do filtro, já tem, vazio).
Cada box vira um `SliverMainAxisGroup` com um `SliverPersistentHeader` preso
(o `HuntBoxHeader`: o mapa, o nome, "N faltam" e "Abrir box") e um
`SliverList` dos itens dela. Os itens continuam observando só a sua página do
`huntPageProvider`, pelo índice na lista inteira.

O item (`HuntTile`) é da **forma**, sem texto de subtítulo. Na 1ª linha vai o
nome, com até duas linhas, e os motivos fora do padrão como ícone (outra
pokébola, não shiny, shiny lock). "Faltando" e "Do GO" não aparecem. Na 2ª
linha, onde caçar: os jogos dos seus saves lado a lado (`HuntGames`, até 6 e
depois "+N"), um divisor e a etiqueta do HOME, que desce quando não cabe. O
sprite é o shiny da forma (o que se procura). A partir de 600 px, tudo fica
numa linha.

Por que dentro de `personal_dex` e não numa feature própria: a lista é uma
visão do dex, e o `SlotActions` (depositar, editar, libertar) precisa
invalidar o `huntPageProvider`. Numa feature separada, uma importaria a outra.

Tocar num item **empilha** (`context.push`) a página do dex já na box e no
slot, com o painel aberto (no compacto, o bottom sheet abre sozinho quando a
URL traz `?slot=`). Com `push`, e não `go`, o voltar retorna à lista com os
filtros como estavam. Na API, cada item é um slot "achatado" com `reasons` e
`shiny_lock` ao lado, por isso o `Hunt.parse` é escrito à mão.

## Saves: Pokémon fora do HOME

O HOME transfere Pokémon para os jogos e de volta. Para não esquecer um
Pokémon num save, o espécime tem uma **localização**: `location` (um
`Save`, ou `null` = no HOME) e `locationSince`.

- **Save** ([`Save`](../lib/features/specimens/domain/models.dart)) é um
  treinador original (nome, TID e versão) marcado como "meu", em
  **Ajustes → Meus saves**
  ([saves_page.dart](../lib/features/specimens/presentation/saves_page.dart)).
  Com o Shiny Charm marcado, o save mostra o sprite do item ao lado do nome
  (`ShinyCharmIcon`, #317), também no seletor ao começar uma caçada e na
  linha do save no cartão.
  Servem OTs de jogos ligados ao HOME (`Save.homeVersions`). O OT continua
  sendo "de onde o Pokémon veio"; o save é "onde ele está".
- **Save só de ida** (`Save.isOneWay`, jogos em `Save.oneWayVersions`: o
  FireRed/LeafGreen do Switch, que manda direto, e os jogos do 3DS da Gen VI
  e VII, que mandam pelo Pokémon Bank; o selo deles é a marca de Kalos ou de
  Alola): o jogo só envia para o HOME. O save
  existe para a caçada (campo "Jogo", filtro "Jogo" das Caçadas e o OT do
  "Encontrei!"), mas nunca é destino: fica fora da folha "Enviar para qual
  save?" (com uma nota no pé), do filtro "Onde está" e numa seção própria
  em Meus saves. O `transferCheck` do backend local recusa por garantia.
  Só destinos ficam em `Save.transferVersions`.
- **Fora do HOME, o espécime continua no slot**, que fica reservado para a
  volta (a API recusa depositar outro ali). Ele continua contando no
  progresso; as contagens trazem `away`, mostrado como "· 2 fora" na box,
  na lista de dexes e nas gerações.
- **Na box**, o slot fica esmaecido com o selo do jogo no canto superior
  direito (`OriginMark.fromVersion`: a marca de origem do jogo do save).
- **Ações** ([location_flow.dart](../lib/features/specimens/presentation/location_flow.dart)),
  reaproveitadas no painel do slot, no detalhe do espécime, na seleção do
  inventário (menu "Ações da seleção") e na tela "Fora do HOME":
  - *Enviar para jogo…*: escolhe o save numa folha. Sem saves, explica e
    oferece abrir Meus saves.
  - *Trazer de volta*: pergunta "Voltou igual / Evoluiu ou mudou de
    forma…" (#456). As formas possíveis vêm de `fetchReturnForms`: as
    evoluções e as outras formas do grupo da espécie na lista curada
    `formChanges` do catálogo (Incarnate ↔ Therian, Rotom…; backend#145).
    Sem nenhuma (a Giratina, cuja Origem o HOME não guarda), só "Voltou
    igual". Escolhida a forma numa lista curta, sem busca, o `evolve` troca
    a forma e tira o espécime do slot antigo (que volta a faltar). A troca
    vem **antes** da transferência: se a forma não servir, nada muda.
  - Todas terminam com `specimensChanged()`, que recarrega slots,
    contagens, inventário e a lista "Fora do HOME".
- **Fora do HOME**
  ([away_page.dart](../lib/features/specimens/presentation/away_page.dart),
  rota `/specimens/away`, atalho na barra do inventário): espécimes
  agrupados por save, o que saiu há mais tempo primeiro, com "Saiu há N
  dias". São poucos, então vêm todos numa página só e o agrupamento é feito
  no app (`AwayPage.group`).
- **Filtro** "Onde está" na folha do inventário: no HOME, fora ou um save
  (`location` da API).

## Shiny locks

Formas sem shiny (`unobtainable`) ou com shiny só por distribuição
(`distro-only`) são cadastradas à mão, em **Ajustes → Shiny locks**, na
feature [`shiny_locks`](../lib/features/shiny_locks/):

- **Lista** ([shiny_locks_page.dart](../lib/features/shiny_locks/presentation/shiny_locks_page.dart)):
  ordem alfabética, filtro por tipo com a contagem, ícone do tipo (cadeado ou
  presente), as primeiras formas e o total. Inativos ficam esmaecidos, com o
  selo "Inativo".
- **Cadastro** ([shiny_lock_form_page.dart](../lib/features/shiny_locks/presentation/shiny_lock_form_page.dart)):
  a mesma tela cria e edita (tela cheia, no Navigator raiz). Nome,
  descrição, tipo (`SegmentedButton`), ativo e formas, adicionadas pelo
  seletor de forma do cadastro de espécime. Os erros da API (nome repetido,
  sem formas) aparecem nos campos, e mexer num campo tira o erro dele.
- **Depois de salvar ou apagar**, `ShinyLockActions` invalida a lista, as
  caçadas (o aviso e o filtro "Shiny locked") e o `formDetailProvider`
  (o aviso no painel do slot e no cadastro de espécime). Na API, só os locks
  **ativos** valem; no `FakeBackend`, os avisos das formas também vêm dos
  locks cadastrados (o seed tem um de exemplo, no Pikachu).

O enum do tipo é o `ShinyLockType`, o mesmo das caçadas (`Hunt.shinyLock`).

## Inventário (aba Espécimes)

A terceira aba lista **todos** os espécimes, depositados ou não:

- **Cabeçalho compacto** (`SpecimenHeadline`, como no Pokémon HOME):
  pokébola, nome/apelido e selos (gênero com `GenderIcon`, shiny, alfa e GO)
  numa linha.
  É o título de cada item da lista (o subtítulo é "Espécie · #0402", com o
  nº da dex nacional) e o nome nos detalhes do espécime e do slot, no lugar
  dos chips de Shiny, Alfa e pokébola. Recebe valores soltos porque o slot
  só tem o resumo do espécime; a pokébola acompanha o tamanho da fonte.
- **Filtros rápidos** na barra: busca por apelido, forma ou nº da dex
  nacional (com um "x" que limpa o campo e busca na hora; o
  `TextEditingController` fica no `State` da página, que também controla o
  debounce), Todos/Disponíveis/Depositados, Shiny, Alfa e GO.
- **Filtros avançados** na folha "Filtros": ordem, pokébola (e "sem"), OT
  (e "sem"), natureza, idioma, tipo (até 2, exige os dois), categoria
  (lendário, mítico, Ultra Beast, bebê, comum; qualquer uma, como nas
  caçadas: o enum `SpeciesCategory` é o mesmo), geração, gênero, habilidade e
  intervalo de captura. Tudo vai num `SpecimenQuery`
  (`toQueryParameters()`) para `GET /specimens/`. Paginação por página e
  decisões de layout em [02-conceitos-flutter.md](02-conceitos-flutter.md), 5.5.
- **Detalhe** ([`SpecimenDetailView`](../lib/features/specimens/presentation/specimen_detail.dart)):
  tela própria no compacto (`/specimens/:id`) e painel ao lado da lista nos
  demais. Ações:
  - Editar (o `SpecimenFormPage` de sempre);
  - Libertar (`SlotActions.releaseSpecimen`);
  - Ver no dex: `GET /slots/{id}/` descobre dex e box, e o app navega para
    `/dexes/:id?box=&slot=`.
- **Novo espécime:** o seletor de forma (`GET /forms/?search=`) e o
  formulário com `depositAfterSave: false` (botão "Salvar").
- **Edição em lote** ([bulk_edit_sheet.dart](../lib/features/specimens/presentation/widgets/bulk_edit_sheet.dart)):
  - toque longo entra no modo de seleção (AppBar contextual; tocar marca e
    desmarca);
  - a seleção **sobrevive** à busca e aos filtros: o lote pode juntar
    resultados de várias buscas. A AppBar mostra "N selecionados" e, se
    houver, "M fora da lista" (`specimenIdsProvider` com os ids da consulta
    atual);
  - o chip "Só selecionados" troca a lista por `SpecimenQuery(ids: ...)`
    (filtro `id` da API), para revisar e desmarcar antes do lote; mudar a
    busca ou um filtro volta para a lista normal;
  - "Selecionar todos os resultados" busca os ids do filtro
    (`GET /specimens/ids/`), inclusive páginas não carregadas, e **soma** à
    seleção;
  - a folha começa com tudo em "Manter" (`SpecimenChanges` de `FieldEdit`);
    confirmação com resumo e aviso de que não dá para desfazer;
  - `PATCH /specimens/bulk/` é tudo ou nada; gênero impossível para algum
    espécime → `GenderConflictFailure` com a lista, e o diálogo oferece
    "Desmarcar estes"; Pokébola impossível no jogo de algum (#439) →
    `BallConflictFailure`, e o diálogo oferece "Tirar os N e aplicar" (tira
    os do conflito e aplica nos outros, sem perguntar de novo).
- **Pokébola pelo jogo de origem** (#439): o catálogo traz `originBalls`
  (backend#144), as bolas possíveis em cada grupo de versões com o caminho
  (captura, só ovo, só presente/evento, não confirmada), lido por
  `Catalog.originBalls`. Vale o jogo do OT; sem ele, todos os jogos da marca
  escolhida; no GO Park, o GO. Sem jogo nem marca, com um jogo que a
  curadoria não cobre ou com um catálogo antigo, não há regra (tudo vale).
  O backend local confere ao cadastrar e editar (`FakeBackend.ballAllowed`,
  erro no campo `pokeball`) e no lote; o formulário só oferece as possíveis;
  um valor de antes da regra aparece com aviso no detalhe e no filtro "Só
  com Pokébola impossível"
- **Libertar em lote** (mesma seleção, botão "Libertar em lote"): antes de
  confirmar, pergunta à API quantos dos marcados estão depositados
  (`GET /specimens/ids/?id=...&available=false`), porque parte deles pode
  estar em páginas não carregadas; a confirmação avisa que esses slots
  ficarão faltantes. `POST /specimens/bulk-release/` é tudo ou nada; depois,
  `specimensChanged()` recarrega inventário, contagens e caçadas, e o
  detalhe aberto ao lado fecha se era de um libertado.
- **Caches entre abas:** o `StatefulShellRoute` mantém as abas vivas, então
  depositar no dex precisa atualizar o inventário e vice-versa. Por isso:
  - `SlotActions` invalida `specimenPageProvider` junto com as contagens;
  - `SlotActions.specimensChanged()` invalida as famílias do dex (`dexProvider`,
    `boxesProvider`, `slotsProvider`) e o detalhe (`specimenProvider`) quando
    algo muda pelo inventário.

## Como adicionar uma feature (receita)

Exemplo: uma tela que lista **todos os specimens**.

1. **Modelo** (se precisar de um novo): em `features/<feature>/domain/models.dart`,
   crie a classe `@freezed` com `fromJson` e rode
   `dart run build_runner build`.
2. **Repositório**: adicione o método na interface
   (`specimens/domain/specimen_repository.dart`) e implemente em:
   - `HttpSpecimenRepository` (chamada Dio dentro de `guardRequest`);
   - `FakeBackend` (mesma regra, em memória).

   O compilador acusa as implementações que faltam.
3. **Provider**: em `specimens/specimen_providers.dart`, crie um
   `FutureProvider.autoDispose` que chama o método.
4. **Tela**: crie um `ConsumerWidget` em `presentation/`, use
   `ref.watch(...).when(...)` com `LoadingView`/`ErrorView`/`EmptyView`.
5. **Rota**: registre em `app_router.dart`. Para virar uma aba, adicione um
   `StatefulShellBranch` e um item em `shellDestinations`
   ([adaptive_shell.dart](../lib/core/responsive/adaptive_shell.dart)), na
   mesma posição (o índice liga um ao outro); confira o
   `settingsDestination`, que aponta o índice de Ajustes. Ajustes é sempre o
   último: no celular, ele fica fora da barra de baixo (o Material recomenda
   no máximo 5 destinos) e abre pela engrenagem `SettingsButton`, que cada
   aba põe nas `actions` do AppBar, com um "voltar" para a última aba (#448).
   No PC, ele fica no fim da barra lateral.
6. **Testes**: teste do repositório HTTP com `http_mock_adapter`, teste do
   `FakeBackend` e teste de widget da tela em tamanho compacto e expandido.
   Rode `flutter test --coverage && dart run tool/check_coverage.dart`.
   Veja [03-testes.md](03-testes.md).

## Decisões e por quês

| Decisão | Motivo |
| --- | --- |
| Modelos freezed servem de domínio e de DTO | App pessoal e pequeno: uma camada de DTO separada só duplicaria código. Se a API divergir do domínio, dá para separar depois. |
| Providers escritos à mão (sem `riverpod_generator`) | Menos código gerado e mais explícito para quem está aprendendo. |
| `Image.network` em vez de pacote de cache | O navegador já faz cache HTTP. `webHtmlElementStrategy.fallback` usa `<img>` se o CORS falhar. |
| Retry automático do Riverpod desligado | Erros de validação não devem ser repetidos; as telas têm "Tentar novamente". |
| Arquivos gerados fora do git | Diffs limpos. O CI e o README mandam rodar o `build_runner`. |
| Nomes de tipos (e, no futuro, golpes) em inglês | Seguem os dados da API (`language: en`). A interface continua em pt-BR; só esses nomes de jogo ficam como no original. |
