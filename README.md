# Games Server

Orquestrador de servidores de jogos. Este repositório centraliza e versiona as **configurações padrão** de cada servidor, para que seja simples recriá-los, replicá-los ou migrá-los para outra máquina.

> Os servidores foram construídos pensando em uma arquitetura **ARM64** (por exemplo Raspberry Pi, Oracle Cloud Ampere, Apple Silicon).

## Servidores configurados

| Pasta | Jogo | Imagem | Porta(s) |
|-------|------|--------|----------|
| [`mine/`](mine/) | Minecraft (Java Edition) | [`itzg/minecraft-server`](https://github.com/itzg/docker-minecraft-server) | `25565` (jogo), `25575` (RCON) |

### mine

Servidor Minecraft Vanilla rodando em Docker.

- `docker-compose.yml`: define o serviço `mc`, a porta e o volume de dados.
- `.env.example`: modelo com todas as variáveis de configuração (memória, dificuldade, RCON, whitelist, auto-pause, etc.). Os valores ativos são os padrões da documentação da imagem.
- `.env`: configuração real da sua instância (**não versionado**).
- `data/`: mundo, logs e arquivos do servidor (**não versionado**).

Configurações padrão atuais: `TYPE=VANILLA`, `VERSION=LATEST`, `MEMORY=1G`, `DIFFICULTY=easy`, `ONLINE_MODE=FALSE` e `ENABLE_RCON=true`.

> [!WARNING]
> Troque o valor de `RCON_PASSWORD` (`change-me`) no seu `.env`. Revise também `ONLINE_MODE=FALSE` e `HARDCORE=TRUE`, que estão ativos no modelo.

## Tecnologias

- **Docker** e **Docker Compose**: execução e orquestração dos servidores.
- **itzg/minecraft-server**: imagem do servidor Minecraft, com suporte multi-arquitetura (inclui ARM64).
- **Arquivos `.env`**: configuração dos servidores sem alterar o `docker-compose.yml`.
- **Git**: versionamento das configurações padrão.

## Dependências básicas

- Linux em ARM64 (também funciona em x86_64).
- [Docker Engine](https://docs.docker.com/engine/install/) 20.10 ou superior.
- [Docker Compose](https://docs.docker.com/compose/install/) v2 (`docker compose`).
- Git.
- RAM livre suficiente para o jogo (mínimo de 1 GB para o Minecraft, conforme `MEMORY`).
- Portas liberadas no firewall e no roteador (ex.: `25565/tcp`).

## Estrutura de arquivos

```
games-server/
├── .gitignore            # ignora .env e dados dos servidores
├── README.md
└── mine/                 # servidor de Minecraft
    ├── docker-compose.yml
    ├── .env.example      # modelo de configuração
```

Cada servidor é uma pasta na raiz, com seu próprio `docker-compose.yml` e `.env.example`.

## Como usar

```bash
cd mine
cp .env.example .env      # ajuste as variáveis desejadas
docker compose up -d      # inicia o servidor
docker compose logs -f    # acompanha os logs
docker compose down       # para o servidor
```

Para executar comandos no servidor: `docker compose exec mc rcon-cli`.


