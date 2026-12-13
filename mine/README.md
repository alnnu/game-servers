# mine — Servidor Minecraft

Servidor Minecraft (Java Edition) em Docker, com **aviso de fechamento** e **mensagens de boas-vindas** configuráveis pelo `.env`.

> **Legenda ★** — marca o que este projeto criou ou alterou em cima da imagem base. Aparece aqui e no [`.env.example`](.env.example).

## Base: imagem `itzg/minecraft-server`

O servidor roda a imagem [`itzg/minecraft-server`](https://github.com/itzg/docker-minecraft-server). Quase toda a configuração é feita por **variáveis de ambiente da imagem**, definidas no `.env` e carregadas pelo `docker-compose.yml` (`env_file: .env`).

- Documentação oficial das variáveis: <https://docker-minecraft-server.readthedocs.io/en/latest/variables/>
- Se uma variável não está explicada aqui, procure na documentação acima.

| Origem | Exemplos | Onde ver |
|---|---|---|
| **Da imagem** | `TYPE`, `VERSION`, `MEMORY`, `DIFFICULTY`, `ENABLE_RCON`, `ENABLE_AUTOPAUSE`, `STOP_SERVER_ANNOUNCE_DELAY` | Documentação da imagem |
| **Da imagem, ajustada ★** | `STOP_SERVER_DELAY_COMMAND`, `STOP_DURATION`, `PRE_START_SCRIPT` | [Seção abaixo](#variáveis-da-imagem-ajustadas-) |
| **Criada neste projeto ★** | `AVISO_*`, `BOASVINDAS_*`, `LOBBY_*` | [Seção abaixo](#variáveis-criadas-neste-projeto-) |

## Estrutura de arquivos

```
mine/
├── docker-compose.yml     # serviço "mc", porta, volumes e stop_grace_period ★
├── .env.example           # modelo de configuração (versionado)
├── .env                   # configuração real da sua instância (não versionado)
├── scripts/               # ★ geradores dos datapacks
│   ├── pre-start.sh       #   roda os geradores (PRE_START_SCRIPT)
│   ├── gen-aviso.sh       #   gera o datapack "aviso"
│   ├── gen-boasvindas.sh  #   gera o datapack "boasvindas"
│   ├── gen-lobby.sh       #   gera o datapack de worldgen "lobby"
│   ├── prepare-lobby-nbt.jar  # executável Java (JRE) que pré-processa o .nbt e extrai a versão do jar
│   └── prepare-lobby-nbt.java # código-fonte do utilitário acima
├── template/              # ★ arquivos .nbt de estrutura (montado em /template:ro)
├── public/img/icon.png    # ícone do servidor
└── data/                  # mundo, logs e arquivos do servidor (não versionado)
```

Os datapacks são **gerados a cada start** em `data/<LEVEL>/datapacks/`. Não edite esses arquivos à mão: a edição é refeita no próximo start. Mude o `.env` ou os scripts.

## Como usar

```bash
cd mine
cp .env.example .env      # ajuste as variáveis desejadas
docker compose up -d      # inicia o servidor
docker compose logs -f    # acompanha os logs
docker compose stop       # para o servidor (com o aviso e o delay)
docker compose restart    # reinicia o servidor (também com o aviso e o delay)
```

- **Aplicar uma mudança do `.env`:** `docker compose up -d`, que recria o container e gera os datapacks de novo.
- **Comandos no servidor:** `docker compose exec mc rcon-cli`.

> [!WARNING]
> Troque o `RCON_PASSWORD` (`change-me`) no seu `.env`. Revise também `ONLINE_MODE=FALSE`.

## Desligamento com aviso ★

Ao parar o servidor, os jogadores recebem um aviso e há um tempo de espera antes do fechamento.

> [!NOTE]
> O aviso e o delay valem para `docker compose stop`, `docker compose restart`, `docker compose down` e Ctrl+C no `docker compose up`, porque todos mandam o mesmo sinal de parada ao container. No `restart`, o servidor sobe de novo depois do fechamento e os datapacks são gerados outra vez (o `PRE_START_SCRIPT` roda a cada start). O container não sabe se vai reiniciar ou desligar, então a mensagem do aviso é a mesma nos dois casos.
>
> **Exceção:** o comando `stop` pelo RCON (`rcon-cli stop`) é o comando nativo do Minecraft e **ignora** o aviso e o delay. O servidor fecha na hora, e o container fica parado.

```mermaid
flowchart TD
    subgraph DOCKER["Comandos do Docker"]
        S1["docker compose stop"]
        S2["docker compose restart"]
        S3["docker compose down"]
        S4["Ctrl+C no docker compose up"]
    end

    S1 & S2 & S3 & S4 --> B["STOP_SERVER_DELAY_COMMAND:<br/>function aviso:shutdown"]
    B --> C["Aviso na tela e no chat para todos<br/>+ flag 'fechando' ligada"]
    C --> D["Espera STOP_SERVER_ANNOUNCE_DELAY segundos"]
    D --> E["Salva o mundo e para (até STOP_DURATION)"]
```

| Peça | Papel |
|---|---|
| `STOP_SERVER_ANNOUNCE_DELAY` | Segundos de espera depois do aviso (imagem). |
| `STOP_SERVER_DELAY_COMMAND` ★ | Comando executado no início da espera. Aqui chama a função do datapack. |
| `STOP_DURATION` ★ | Tempo que o container espera o servidor terminar depois do aviso. |
| `stop_grace_period` ★ (`docker-compose.yml`) | Quanto tempo o **Docker** espera antes de forçar a parada. |

> [!IMPORTANT]
> O `stop_grace_period` precisa ser **maior** que `STOP_SERVER_ANNOUNCE_DELAY` + `STOP_DURATION`. O Docker espera só 10s por padrão, e depois força a parada, o que corta o delay. Hoje está em `6m` (360s) para o delay de 300s mais os 90s de `STOP_DURATION`. Se aumentar o delay, aumente o `stop_grace_period`.

## Mensagens automáticas ★

| Mensagem | Quem vê | Quando |
|---|---|---|
| Aviso de fechamento (tela + chat + som) | **Todos** os jogadores online | Ao parar o servidor |
| Aviso de fechamento para quem entra | Só quem entrou | Entrar durante a espera do fechamento |
| Boas-vindas no **chat** | Só quem entrou | **Toda vez** que entra |
| `{nick jogador} entrou no servidor!` no chat | Quem já está online | Toda vez que alguém entra |
| Boas-vindas na **tela** (título) | Só quem entrou | Só na **primeira vez** de cada jogador |

**Prioridade:** o aviso de fechamento vem primeiro. Enquanto o servidor está fechando, quem entra vê só o aviso, e as boas-vindas e o "{nick jogador} entrou" não aparecem. As duas mensagens nunca aparecem juntas.

## Variáveis criadas neste projeto ★

Não existem na imagem. São lidas pelos scripts de [`scripts/`](scripts/) e viram datapacks. Placeholders: `{TEMPO}` (nos textos do aviso) vira o valor de `STOP_SERVER_ANNOUNCE_DELAY`, como "5 minutos". `{JOGADOR}` (nos textos de boas-vindas) vira o nome de quem entrou. Cores aceitam nomes (`red`, `gold`, `yellow`, `green`, `aqua`, `blue`, `light_purple`, `white`, `gray`...) ou `#RRGGBB`.

### Aviso de fechamento — `gen-aviso.sh`

| Variável | Padrão | Descrição |
|---|---|---|
| `AVISO_PREFIX` | `Aviso servidor` | Prefixo das mensagens, mostrado como `[prefixo]`. |
| `AVISO_MSG` | `O servidor vai fechar em {TEMPO}!` | Mensagem do aviso geral. |
| `AVISO_MSG_ENTRADA` | `O servidor está prestes a fechar!` | Mensagem para quem entra durante o fechamento. |
| `AVISO_SUBTITLE` | `Salve seu progresso!` | Subtítulo na tela. |
| `AVISO_COLOR_PREFIX` | `red` | Cor do prefixo. |
| `AVISO_COLOR_MSG` | `gold` | Cor da mensagem. |
| `AVISO_COLOR_SUBTITLE` | `yellow` | Cor do subtítulo. |
| `AVISO_SOUND` | `minecraft:block.note_block.bell` | Som tocado junto com o aviso. |

### Boas-vindas — `gen-boasvindas.sh`

| Variável | Padrão | Descrição |
|---|---|---|
| `BOASVINDAS_ATIVO` | `true` | `false` desliga as boas-vindas e o "{nick jogador} entrou". |
| `BOASVINDAS_PREFIX` | `Servidor` | Prefixo das mensagens de chat. |
| `BOASVINDAS_COLOR_PREFIX` | `green` | Cor do prefixo. |
| `BOASVINDAS_MSG` | `Olá, {JOGADOR}! Seja bem-vindo ao servidor.` | Chat de quem entrou. |
| `BOASVINDAS_COLOR_MSG` | `yellow` | Cor dessa mensagem. |
| `BOASVINDAS_MSG_ENTROU` | `{JOGADOR} entrou no servidor!` | Chat de quem já está online. |
| `BOASVINDAS_COLOR_ENTROU` | `yellow` | Cor dessa mensagem. |
| `BOASVINDAS_TITULO` | `Bem-vindo, {JOGADOR}!` | Título na tela (primeira vez). |
| `BOASVINDAS_COLOR_TITULO` | `green` | Cor do título. |
| `BOASVINDAS_SUBTITULO` | `Divirta-se no servidor` | Subtítulo na tela. |
| `BOASVINDAS_COLOR_SUBTITULO` | `aqua` | Cor do subtítulo. |
| `BOASVINDAS_SOUND` | `minecraft:entity.player.levelup` | Som da primeira vez. |

### Lobby no spawn (worldgen) — `gen-lobby.sh`

Gera um datapack de *worldgen* antes da criação do mundo que:
- cria um **bioma dedicado** (`lobby:spawn_clearing`, clonado do `plains` da versão instalada e injetado no Overworld) ao redor de `(0, 0)` **sem árvores, sem folhas/leaf_litter, sem lagos e sem cavernas de superfície**, mantendo 100% dos biomas vanilla fora da clareira;
- molda o relevo circularmente antes da geração dos blocos (platô plano acima do nível do mar + rampa suave sem paredes para cima ou para baixo);
- encaixa a construção `.nbt` no nível exato do solo no spawn e ativa a **Safe Zone** circular.

| Variável | Padrão | Descrição |
|---|---|---|
| `LOBBY_ATIVO` | `true` | `false` remove o datapack do lobby. |
| `LOBBY_NBT_SOURCE` | `/template/testess.nbt` | Caminho do `.nbt` de origem dentro do container. |
| `LOBBY_NAMESPACE` | `lobby` | Namespace e pasta do datapack gerado. |
| `LOBBY_FLAT_RADIUS` | *(automático)* | Raio do platô plano ao redor de `(0, 0)` (padrão: raio da construção + 1). |
| `LOBBY_BLEND_RADIUS` | `60` | Raio final da rampa suave de mescla com o terreno natural. |
| `LOBBY_MIN_Y` | `68` | Altitude mínima do piso (acima de `sea_level = 63` e de cânions para nunca ficar na água). |
| `LOBBY_MAX_Y` | `120` | Altitude máxima do piso. |
| `LOBBY_CLEAR_HEIGHT` | `36` | Altura de ar livre dentro do perímetro da construção (evita copas de árvores). |
| `LOBBY_FOUNDATION_DEPTH` | `8` | Camadas de fundação sólida (terra + pedra) sob o piso contra cavernas. |
| `LOBBY_SAFEZONE_ATIVO` | `true` | Ativa a Safe Zone circular no lobby (sem dano, sem fome, sem mobs hostis e modo aventura para não-admins). |
| `LOBBY_SAFEZONE_RADIUS` | *(automático)* | Raio da Safe Zone a partir do centro (padrão: raio da construção + 1). |
| `LOBBY_ADMINS` | *(vazio)* | Nicks extras liberados para quebrar/colocar blocos na Safe Zone (além de `OPS`, `ops.json` e `/tag <nick> add lobby_admin`). |
| `LOBBY_SAFEZONE_MSG_ATIVO` | `true` | Ativa/desativa avisos (chat + título + som) ao entrar/sair da Safe Zone. |
| `LOBBY_SAFEZONE_PREFIX` / `COLOR_PREFIX` | `Safe Zone` / `aqua` | Prefixo `[Safe Zone]` no chat. |
| `LOBBY_SAFEZONE_ENTRAR_*` | `Safe Zone` / `Você está protegido nesta área` | Título, subtítulo, chat, cores e som ao entrar na Safe Zone (não sobrescreve o título de boas-vindas na 1ª entrada nem o aviso de fechamento). |
| `LOBBY_SAFEZONE_SAIR_*` | `Zona Livre` / `Cuidado! Dano e monstros ativos` | Título, subtítulo, chat, cores e som ao sair da Safe Zone. |

## Variáveis da imagem ajustadas ★

São variáveis **da imagem** que este projeto ativou ou alterou. No `.env.example` elas têm o comentário `# ★ ajustado:`.

| Variável | Valor | O que faz neste projeto |
|---|---|---|
| `STOP_SERVER_DELAY_COMMAND` | `function aviso:shutdown` | Chama a função do datapack ao parar o servidor. |
| `STOP_DURATION` | `90` | Padrão da imagem é 60. Dá mais tempo para salvar o mundo depois do aviso. |
| `PRE_START_SCRIPT` | `/scripts/pre-start.sh` | Gera os datapacks antes de iniciar o servidor. |

## Scripts

| Script | Papel |
|---|---|
| `pre-start.sh` | Roda os geradores, um de cada vez. Se um falhar, os outros continuam. |
| `gen-aviso.sh` | Gera só o datapack `aviso`. Também tem o decisor que dá prioridade ao fechamento. |
| `gen-boasvindas.sh` | Gera só o datapack `boasvindas`. |
| `gen-lobby.sh` | Gera o datapack de worldgen `lobby` (com apoio de `prepare-lobby-nbt.java`). |

Cada script escreve só na sua pasta e troca o datapack inteiro de uma vez, então um não sobrescreve o outro. Para mudar **textos e cores**, edite o `.env`. Para mudar o **formato** das mensagens (por exemplo, tirar o negrito ou o som), edite o bloco de comandos dentro do script correspondente.

