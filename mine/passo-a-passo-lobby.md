# Transformar construção em lobby (.nbt + datapack)

## 1. Salvar a construção como `.nbt` (no mapa superflat)
1. Entre no mapa como op, com cheats ativados.
2. Pegue um **Bloco de Estrutura**: `/give @s structure_block`.
3. Coloque o bloco no **centro** da construção (o offset é relativo a ele) e abra a interface.
4. Mude o modo para **SAVE**.
5. Nome: `lobby` (arquivo `minecraft:lobby`).
6. Configure:
   - **Relative Position (offset):** `-21 -10 -21`
   - **Size:** `43 20 43`
7. Use **DETECT**/veja a caixa para confirmar que cobre tudo.
8. Desmarque **Include Entities** se não quiser mobs. Clique em **SAVE**.

O arquivo vai para `<mundo-superflat>/generated/minecraft/structures/lobby.nbt`.

## 2. Colocar no datapack do servidor
Estrutura:
```
data/world/datapacks/lobby/
├── pack.mcmeta
└── data/lobby/structure/lobby.nbt
```
- A pasta é `structure` (singular) nas versões recentes (1.21+).
- `pack.mcmeta` (confira o `pack_format` da versão 26.3):
```json
{ "pack": { "description": "Lobby", "pack_format": 81 } }
```
Copiar o arquivo:
```
mkdir -p data/world/datapacks/lobby/data/lobby/structure
cp lobby.nbt data/world/datapacks/lobby/data/lobby/structure/
```
Depois rode `/reload` e confirme com `/datapack list`.

## 3. Colocar no spawn
No spawn do servidor:
```
/place template lobby:lobby ~-21 ~-10 ~-21
```
(Use o canto de origem da estrutura: o canto mínimo é o offset `-21 -10 -21` relativo ao bloco.)
Depois: `/setworldspawn ~ ~ ~`. Para proteger, use `spawn-protection` no `server.properties`.
