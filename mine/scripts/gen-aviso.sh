#!/bin/bash
# Gera o datapack "aviso" (namespace aviso) a partir das variáveis AVISO_* do .env.
# Roda a cada start do container via scripts/pre-start.sh.
#
# Funções geradas:
#   aviso:shutdown -> chamada ao parar o servidor (STOP_SERVER_DELAY_COMMAND): avisa todos
#                     e liga a flag #fechando
#   aviso:entrada  -> aviso de fechamento para quem entra durante o delay
#   aviso:entrou   -> DISPATCHER: decide entre aviso de fechamento e boas-vindas
#                     (o aviso de fechamento tem prioridade)
#   aviso:tick     -> detecta jogadores que acabaram de entrar
#   aviso:load     -> ao iniciar/recarregar: cria placares e desliga a flag
#
# Este script escreve SOMENTE em datapacks/aviso.

AVISO_PREFIX="${AVISO_PREFIX:-Aviso servidor}"
# padrão com {TEMPO} em variável separada: um } dentro de ${VAR:-...} encerraria o padrão
DEF_MSG='O servidor vai fechar em {TEMPO}!'
AVISO_MSG="${AVISO_MSG:-$DEF_MSG}"
AVISO_MSG_ENTRADA="${AVISO_MSG_ENTRADA:-O servidor está prestes a fechar!}"
AVISO_SUBTITLE="${AVISO_SUBTITLE:-Salve seu progresso!}"
AVISO_COLOR_PREFIX="${AVISO_COLOR_PREFIX:-red}"
AVISO_COLOR_MSG="${AVISO_COLOR_MSG:-gold}"
AVISO_COLOR_SUBTITLE="${AVISO_COLOR_SUBTITLE:-yellow}"
AVISO_SOUND="${AVISO_SOUND:-minecraft:block.note_block.bell}"

# {TEMPO} vira o valor de STOP_SERVER_ANNOUNCE_DELAY (ex: "5 minutos")
SECS="${STOP_SERVER_ANNOUNCE_DELAY:-0}"
if [ "$SECS" -ge 60 ] 2>/dev/null && [ $((SECS % 60)) -eq 0 ]; then
  N=$((SECS / 60)); [ "$N" -eq 1 ] && TEMPO="1 minuto" || TEMPO="$N minutos"
else
  [ "$SECS" -eq 1 ] && TEMPO="1 segundo" || TEMPO="$SECS segundos"
fi
AVISO_MSG="${AVISO_MSG//\{TEMPO\}/$TEMPO}"
AVISO_MSG_ENTRADA="${AVISO_MSG_ENTRADA//\{TEMPO\}/$TEMPO}"
AVISO_SUBTITLE="${AVISO_SUBTITLE//\{TEMPO\}/$TEMPO}"

# escapa \ e " para uso dentro de JSON
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

P=$(esc "$AVISO_PREFIX")
M=$(esc "$AVISO_MSG")
ME=$(esc "$AVISO_MSG_ENTRADA")
S=$(esc "$AVISO_SUBTITLE")

# emit <seletor> <mensagem já escapada>: título + chat + som
emit() {
cat <<EOF
title $1 times 10 200 20
title $1 subtitle {"text":"$S","color":"$AVISO_COLOR_SUBTITLE"}
title $1 title [{"text":"$P: ","color":"$AVISO_COLOR_PREFIX","bold":true},{"text":"$2","color":"$AVISO_COLOR_MSG","bold":true}]
tellraw $1 [{"text":"[","color":"dark_gray"},{"text":"$P","color":"$AVISO_COLOR_PREFIX","bold":true},{"text":"] ","color":"dark_gray"},{"text":"$2","color":"$AVISO_COLOR_MSG"}]
playsound $AVISO_SOUND master $1 ~ ~ ~ 1 1
EOF
}

DEST="/data/${LEVEL:-world}/datapacks/aviso"
# monta em pasta temporária e troca no final (o servidor nunca vê um pack pela metade)
TMP=$(mktemp -d)
FN="$TMP/data/aviso/function"
TAGS="$TMP/data/minecraft/tags/function"
mkdir -p "$FN" "$TAGS"

cat > "$TMP/pack.mcmeta" <<EOF
{"pack":{"description":"Aviso de desligamento do servidor","min_format":121,"max_format":121}}
EOF

# ao parar: liga a flag e avisa todos
{
  echo "scoreboard objectives add aviso dummy"
  echo "scoreboard players set #fechando aviso 1"
  emit "@a" "$M"
} > "$FN/shutdown.mcfunction"

# aviso para quem entra durante o fechamento
emit "@s" "$ME" > "$FN/entrada.mcfunction"

# detecta quem acabou de entrar:
#  - sem a tag "registrado": primeira entrada de sempre
#  - saiu >= 1: voltou ao servidor
cat > "$FN/tick.mcfunction" <<EOF
execute as @a[tag=!registrado] run function aviso:entrou
execute as @a[scores={saiu=1..}] run function aviso:entrou
EOF

# DISPATCHER (executa como o jogador que entrou). Prioridade: fechamento > boas-vindas.
#  - boasvindas:chat  -> toda vez que entra
#  - boasvindas:tela  -> só na primeira vez (tag "conhecido", dada pela própria função)
# A checagem de "conhecido" precisa vir ANTES de boasvindas:tela dar a tag.
cat > "$FN/entrou.mcfunction" <<EOF
execute if score #fechando aviso matches 1 run function aviso:entrada
execute unless score #fechando aviso matches 1 run function boasvindas:chat
execute unless score #fechando aviso matches 1 unless entity @s[tag=conhecido] run function boasvindas:tela
tag @s add registrado
scoreboard players set @s saiu 0
EOF

cat > "$FN/load.mcfunction" <<EOF
scoreboard objectives add aviso dummy
scoreboard objectives add saiu minecraft.custom:minecraft.leave_game
scoreboard players set #fechando aviso 0
EOF

echo '{"values":["aviso:tick"]}' > "$TAGS/tick.json"
echo '{"values":["aviso:load"]}' > "$TAGS/load.json"

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
mv "$TMP" "$DEST"
chmod -R a+rX "$DEST"
echo "[aviso] datapack gerado em $DEST"
