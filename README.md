# Games Server

Orquestrador de servidores de jogos. Este repositório centraliza e versiona as **configurações padrão** de cada servidor, para que seja simples recriá-los, replicá-los ou migrá-los para outra máquina.

> Os servidores foram construídos pensando em uma arquitetura **ARM64** (por exemplo Raspberry Pi, Oracle Cloud Ampere, Apple Silicon).

## Servidores

| Pasta | Jogo | Documentação |
|-------|------|--------------|
| [`mine/`](mine/) | Minecraft (Java Edition) | [mine/README.md](mine/README.md) |

## Tecnologias

- **Docker** e **Docker Compose**: execução e orquestração dos servidores.
- **itzg/minecraft-server**: imagem do servidor Minecraft, com suporte multi-arquitetura (inclui ARM64).
- **Arquivos `.env`**: configuração dos servidores sem alterar o `docker-compose.yml`.
- **Datapacks e Bash**: scripts que geram o aviso de fechamento e as boas-vindas do Minecraft.
- **Git**: versionamento das configurações padrão.

## Dependências básicas

- Linux em ARM64 (também funciona em x86_64).
- [Docker Engine](https://docs.docker.com/engine/install/) 20.10 ou superior.
- [Docker Compose](https://docs.docker.com/compose/install/) v2 (`docker compose`).
- Git.
- RAM livre suficiente para o jogo (mínimo de 1 GB para o Minecraft, conforme `MEMORY`).
- Portas liberadas no firewall e no roteador (ex.: `25565/tcp`).
