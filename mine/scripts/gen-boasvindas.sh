#!/bin/bash
# Gera o datapack "boasvindas" (namespace boasvindas) a partir das variáveis BOASVINDAS_* do .env.
# Roda a cada start do container via scripts/pre-start.sh.
#
# Funções geradas (chamadas pelo dispatcher aviso:entrou, que dá prioridade ao aviso de fechamento):
#   boasvindas:chat -> chat, toda vez que o jogador entra: boas-vindas para ele e
#                      "{nick jogador} entrou no servidor!" para quem já está online (ambas com prefixo)
#   boasvindas:tela -> título na tela, só na primeira vez (dá a tag "conhecido")
#
# {JOGADOR} nos textos vira o nome de quem entrou.
# Este script escreve SOMENTE em datapacks/boasvindas.

BOASVINDAS_ATIVO="${BOASVINDAS_ATIVO:-true}"
# padrões com {JOGADOR} ficam em variáveis separadas: um } dentro de ${VAR:-...} encerraria o padrão
DEF_TITULO='Bem-vindo, {JOGADOR}!'
DEF_MSG='Olá, {JOGADOR}! Seja bem-vindo ao servidor.'
BOASVINDAS_TITULO="${BOASVINDAS_TITULO:-$DEF_TITULO}"
BOASVINDAS_SUBTITULO="${BOASVINDAS_SUBTITULO:-Divirta-se no servidor}"
BOASVINDAS_MSG="${BOASVINDAS_MSG:-$DEF_MSG}"
BOASVINDAS_PREFIX="${BOASVINDAS_PREFIX:-Servidor}"
BOASVINDAS_COLOR_PREFIX="${BOASVINDAS_COLOR_PREFIX:-green}"
DEF_ENTROU='{JOGADOR} entrou no servidor!'
BOASVINDAS_MSG_ENTROU="${BOASVINDAS_MSG_ENTROU:-$DEF_ENTROU}"
BOASVINDAS_COLOR_ENTROU="${BOASVINDAS_COLOR_ENTROU:-yellow}"
BOASVINDAS_COLOR_TITULO="${BOASVINDAS_COLOR_TITULO:-green}"
BOASVINDAS_COLOR_SUBTITULO="${BOASVINDAS_COLOR_SUBTITULO:-aqua}"
BOASVINDAS_COLOR_MSG="${BOASVINDAS_COLOR_MSG:-yellow}"
BOASVINDAS_SOUND="${BOASVINDAS_SOUND:-minecraft:entity.player.levelup}"

# escapa \ e " para uso dentro de JSON
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# jtext <texto> <cor> [extra json]: texto -> array JSON, trocando {JOGADOR} pelo seletor @s
jtext() {
  local t="$1" color="$2" extra="$3" out="" before
  while [[ "$t" == *"{JOGADOR}"* ]]; do
    before="${t%%\{JOGADOR\}*}"
    t="${t#*\{JOGADOR\}}"
    out+="{\"text\":\"$(esc "$before")\",\"color\":\"$color\"$extra},{\"selector\":\"@s\",\"color\":\"$color\"$extra},"
  done
  out+="{\"text\":\"$(esc "$t")\",\"color\":\"$color\"$extra}"
  printf '[%s]' "$out"
}

# prefixo no mesmo estilo do aviso de fechamento: [Prefixo] (colchetes cinza, nome em negrito colorido)
PREFIXO='{"text":"[","color":"dark_gray"},{"text":"'"$(esc "$BOASVINDAS_PREFIX")"'","color":"'"$BOASVINDAS_COLOR_PREFIX"'","bold":true},{"text":"] ","color":"dark_gray"}'

# jtext_full <texto> <cor>: como jtext, mas sem os colchetes externos (para juntar com o prefixo)
jbody() { local j; j=$(jtext "$1" "$2"); printf '%s' "${j:1:${#j}-2}"; }

DEST="/data/${LEVEL:-world}/datapacks/boasvindas"
TMP=$(mktemp -d)
FN="$TMP/data/boasvindas/function"
mkdir -p "$FN"

cat > "$TMP/pack.mcmeta" <<EOF
{"pack":{"description":"Boas-vindas do servidor","min_format":121,"max_format":121}}
EOF

if [ "$BOASVINDAS_ATIVO" = "true" ] || [ "$BOASVINDAS_ATIVO" = "TRUE" ]; then
  # chat: quem entrou recebe as boas-vindas; quem já está online recebe "{nick jogador} entrou no servidor!"
  # (a tag "entrando" é temporária: só exclui quem entrou do @a e é removida na mesma execução)
  cat > "$FN/chat.mcfunction" <<EOF
tellraw @s [$PREFIXO,$(jbody "$BOASVINDAS_MSG" "$BOASVINDAS_COLOR_MSG")]
tag @s add entrando
tellraw @a[tag=!entrando] [$PREFIXO,$(jbody "$BOASVINDAS_MSG_ENTROU" "$BOASVINDAS_COLOR_ENTROU")]
tag @s remove entrando
EOF
  cat > "$FN/tela.mcfunction" <<EOF
title @s times 10 80 20
title @s subtitle $(jtext "$BOASVINDAS_SUBTITULO" "$BOASVINDAS_COLOR_SUBTITULO")
title @s title $(jtext "$BOASVINDAS_TITULO" "$BOASVINDAS_COLOR_TITULO" ',"bold":true')
playsound $BOASVINDAS_SOUND master @s ~ ~ ~ 1 1
tag @s add conhecido
EOF
else
  # desativado: funções existem (o dispatcher as chama) mas não fazem nada
  echo "# boas-vindas desativadas" > "$FN/chat.mcfunction"
  echo "# boas-vindas desativadas" > "$FN/tela.mcfunction"
fi

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
mv "$TMP" "$DEST"
chmod -R a+rX "$DEST"
echo "[boasvindas] datapack gerado em $DEST"
