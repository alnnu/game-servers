#!/bin/bash
# Gera o datapack de worldgen do lobby (namespace configurável, padrão "lobby")
# para carregar a construção .nbt no spawn (0, 0) moldando o terreno ANTES da
# geração de blocos, com mescla circular suave, sem água, sem ar sob a base e
# sem paredes para cima ou para baixo.
#
# Roda a cada start do container via scripts/pre-start.sh (PRE_START_SCRIPT).
# Requer apenas bash + java (já presentes na imagem itzg/minecraft-server).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JAVA_HELPER_JAR="${SCRIPT_DIR}/prepare-lobby-nbt.jar"
JAVA_HELPER_SRC="${SCRIPT_DIR}/prepare-lobby-nbt.java"

# Executa o helper via .jar (compatível com JRE sem javac, como itzg/minecraft-server),
# com fallback para fonte .java se apenas o .java existir em ambiente com JDK.
run_helper() {
  if [ -f "${JAVA_HELPER_JAR}" ]; then
    java -jar "${JAVA_HELPER_JAR}" "$@"
  elif [ -f "${JAVA_HELPER_SRC}" ]; then
    java "${JAVA_HELPER_SRC}" "$@"
  else
    echo "[ERRO] [${NS}] Helper Java não encontrado em '${JAVA_HELPER_JAR}'." >&2
    return 1
  fi
}

# ==============================================================================
# Configurações (.env)
# ==============================================================================
LOBBY_ATIVO="${LOBBY_ATIVO:-true}"
LOBBY_NBT_SOURCE="${LOBBY_NBT_SOURCE:-${NBT_SOURCE:-/template/testess.nbt}}"
DATA_DIR="${DATA_DIR:-/data}"
WORLD_DIR="${WORLD_DIR:-${DATA_DIR}/${LEVEL:-world}}"
NS="${LOBBY_NAMESPACE:-${NAMESPACE:-lobby}}"
LOBBY_FLAT_RADIUS="${LOBBY_FLAT_RADIUS:-}"
LOBBY_BLEND_RADIUS="${LOBBY_BLEND_RADIUS:-60}"
LOBBY_MIN_Y="${LOBBY_MIN_Y:-68}"
LOBBY_MAX_Y="${LOBBY_MAX_Y:-120}"
LOBBY_CLEAR_HEIGHT="${LOBBY_CLEAR_HEIGHT:-36}"
LOBBY_FOUNDATION_DEPTH="${LOBBY_FOUNDATION_DEPTH:-8}"
LOBBY_SAFEZONE_ATIVO="${LOBBY_SAFEZONE_ATIVO:-true}"
LOBBY_SAFEZONE_RADIUS="${LOBBY_SAFEZONE_RADIUS:-}"
LOBBY_ADMINS="${LOBBY_ADMINS:-}"
OPS="${OPS:-}"

# Mensagens de entrada/saída da Safe Zone (mesmo estilo de boas-vindas)
LOBBY_SAFEZONE_MSG_ATIVO="${LOBBY_SAFEZONE_MSG_ATIVO:-true}"
LOBBY_SAFEZONE_PREFIX="${LOBBY_SAFEZONE_PREFIX:-Safe Zone}"
LOBBY_SAFEZONE_COLOR_PREFIX="${LOBBY_SAFEZONE_COLOR_PREFIX:-aqua}"
LOBBY_SAFEZONE_ENTRAR_TITULO="${LOBBY_SAFEZONE_ENTRAR_TITULO:-Safe Zone}"
LOBBY_SAFEZONE_ENTRAR_SUBTITULO="${LOBBY_SAFEZONE_ENTRAR_SUBTITULO:-Você está protegido nesta área}"
LOBBY_SAFEZONE_ENTRAR_MSG="${LOBBY_SAFEZONE_ENTRAR_MSG:-Você entrou na Safe Zone!}"
LOBBY_SAFEZONE_COLOR_ENTRAR_TITULO="${LOBBY_SAFEZONE_COLOR_ENTRAR_TITULO:-green}"
LOBBY_SAFEZONE_COLOR_ENTRAR_SUBTITULO="${LOBBY_SAFEZONE_COLOR_ENTRAR_SUBTITULO:-aqua}"
LOBBY_SAFEZONE_COLOR_ENTRAR_MSG="${LOBBY_SAFEZONE_COLOR_ENTRAR_MSG:-green}"
LOBBY_SAFEZONE_SOUND_ENTRAR="${LOBBY_SAFEZONE_SOUND_ENTRAR:-minecraft:block.note_block.chime}"
LOBBY_SAFEZONE_SAIR_TITULO="${LOBBY_SAFEZONE_SAIR_TITULO:-Zona Livre}"
LOBBY_SAFEZONE_SAIR_SUBTITULO="${LOBBY_SAFEZONE_SAIR_SUBTITULO:-Cuidado! Dano e monstros ativos}"
LOBBY_SAFEZONE_SAIR_MSG="${LOBBY_SAFEZONE_SAIR_MSG:-Você saiu da Safe Zone!}"
LOBBY_SAFEZONE_COLOR_SAIR_TITULO="${LOBBY_SAFEZONE_COLOR_SAIR_TITULO:-red}"
LOBBY_SAFEZONE_COLOR_SAIR_SUBTITULO="${LOBBY_SAFEZONE_COLOR_SAIR_SUBTITULO:-yellow}"
LOBBY_SAFEZONE_COLOR_SAIR_MSG="${LOBBY_SAFEZONE_COLOR_SAIR_MSG:-gold}"
LOBBY_SAFEZONE_SOUND_SAIR="${LOBBY_SAFEZONE_SOUND_SAIR:-minecraft:block.note_block.bass}"

esc_json() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

DATAPACK_DIR="${WORLD_DIR}/datapacks/${NS}"
LEGACY_DIR="${WORLD_DIR}/datapacks/${NS}_pack"

# ==============================================================================
# Idempotência e segurança
# ==============================================================================
if [ "${LOBBY_ATIVO,,}" != "true" ]; then
  rm -rf "${DATAPACK_DIR}" "${LEGACY_DIR}"
  echo "[${NS}] desativado (LOBBY_ATIVO=${LOBBY_ATIVO})"
  exit 0
fi

if [ ! -f "${LOBBY_NBT_SOURCE}" ]; then
  echo "[WARN] [${NS}] Arquivo .nbt não encontrado em '${LOBBY_NBT_SOURCE}'. Datapack não gerado." >&2
  exit 0
fi

if [ ! -f "${JAVA_HELPER_JAR}" ] && [ ! -f "${JAVA_HELPER_SRC}" ]; then
  echo "[ERRO] [${NS}] Utilitário '${JAVA_HELPER_JAR}' não encontrado." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

DF_NS_DIR="${TMP_DIR}/data/${NS}/worldgen/density_function"
DF_MC_DIR="${TMP_DIR}/data/minecraft/worldgen/density_function/overworld"
FN_DIR="${TMP_DIR}/data/${NS}/function"
PRED_DIR="${TMP_DIR}/data/${NS}/predicate"
MC_FN_TAGS="${TMP_DIR}/data/minecraft/tags/function"
MC_BIOME_TAGS="${TMP_DIR}/data/minecraft/tags/worldgen/biome"
ENTITY_TAGS="${TMP_DIR}/data/${NS}/tags/entity_type"
mkdir -p \
  "${TMP_DIR}/data/${NS}/structure" \
  "${TMP_DIR}/data/${NS}/worldgen/biome" \
  "${TMP_DIR}/data/minecraft/worldgen/world_preset" \
  "${DF_NS_DIR}" \
  "${DF_MC_DIR}" \
  "${TMP_DIR}/data/${NS}/worldgen/template_pool" \
  "${TMP_DIR}/data/${NS}/worldgen/structure" \
  "${TMP_DIR}/data/${NS}/worldgen/structure_set" \
  "${FN_DIR}" \
  "${PRED_DIR}" \
  "${MC_FN_TAGS}" \
  "${MC_BIOME_TAGS}" \
  "${ENTITY_TAGS}"

# ==============================================================================
# 1. Extrai pack_format e density_functions vanilla do jar do servidor (se existir)
# ==============================================================================
PACK_FORMAT="129"
EXTRACT_OUT="$(run_helper --extract-vanilla "${DATA_DIR}" "${DF_NS_DIR}")"
while IFS='=' read -r k v; do
  if [ "$k" = "PACK_FORMAT" ] && [ -n "$v" ]; then
    PACK_FORMAT="$v"
  fi
done <<< "${EXTRACT_OUT}"

# Fallbacks (Minecraft 26.3) caso o jar ainda não exista no momento do pré-start
if [ ! -f "${DF_NS_DIR}/raw_continents.json" ]; then
  cat > "${DF_NS_DIR}/raw_continents.json" <<'EOF'
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:noise",
    "noise": "minecraft:continentalness",
    "shift_x": "minecraft:shift_x",
    "shift_z": "minecraft:shift_z",
    "xz_scale": 0.25,
    "y_scale": 0.0
  }
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/raw_ridges.json" ]; then
  cat > "${DF_NS_DIR}/raw_ridges.json" <<'EOF'
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:noise",
    "noise": "minecraft:ridge",
    "shift_x": "minecraft:shift_x",
    "shift_z": "minecraft:shift_z",
    "xz_scale": 0.25,
    "y_scale": 0.0
  }
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/raw_temperature.json" ]; then
  cat > "${DF_NS_DIR}/raw_temperature.json" <<'EOF'
{
  "type": "minecraft:noise",
  "noise": "minecraft:temperature",
  "shift_x": "minecraft:shift_x",
  "shift_z": "minecraft:shift_z",
  "xz_scale": 0.25,
  "y_scale": 0.0
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/raw_vegetation.json" ]; then
  cat > "${DF_NS_DIR}/raw_vegetation.json" <<'EOF'
{
  "type": "minecraft:noise",
  "noise": "minecraft:vegetation",
  "shift_x": "minecraft:shift_x",
  "shift_z": "minecraft:shift_z",
  "xz_scale": 0.25,
  "y_scale": 0.0
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/raw_erosion.json" ]; then
  cat > "${DF_NS_DIR}/raw_erosion.json" <<'EOF'
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:noise",
    "noise": "minecraft:erosion",
    "shift_x": "minecraft:shift_x",
    "shift_z": "minecraft:shift_z",
    "xz_scale": 0.25,
    "y_scale": 0.0
  }
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/raw_preliminary_surface_level.json" ]; then
  cat > "${DF_NS_DIR}/raw_preliminary_surface_level.json" <<'EOF'
{
  "type": "minecraft:find_top_surface",
  "cell_height": 8,
  "density": {
    "type": "minecraft:add",
    "left": {
      "type": "minecraft:lerp",
      "alpha": {
        "type": "minecraft:gradient",
        "axis": "y",
        "from_coordinate": -64,
        "from_value": 0.0,
        "to_coordinate": -40,
        "to_value": 1.0
      },
      "first": 0.1171875,
      "second": {
        "type": "minecraft:lerp",
        "alpha": {
          "type": "minecraft:gradient",
          "axis": "y",
          "from_coordinate": 240,
          "from_value": 1.0,
          "to_coordinate": 256,
          "to_value": 0.0
        },
        "first": -0.078125,
        "second": {
          "type": "minecraft:clamp",
          "input": {
            "type": "minecraft:add",
            "left": {
              "type": "minecraft:mul",
              "left": {
                "type": "minecraft:quarter_negative",
                "input": {
                  "type": "minecraft:mul",
                  "left": {
                    "type": "minecraft:add",
                    "left": {
                      "type": "minecraft:gradient",
                      "axis": "y",
                      "from_coordinate": -64,
                      "from_value": 1.5,
                      "to_coordinate": 320,
                      "to_value": -1.5
                    },
                    "right": "minecraft:overworld/offset"
                  },
                  "right": "minecraft:overworld/factor"
                }
              },
              "right": 4.0
            },
            "right": -0.703125
          },
          "max": 64.0,
          "min": -64.0
        }
      }
    },
    "right": -0.390625
  },
  "lower_bound": -64,
  "upper_bound": {
    "type": "minecraft:clamp",
    "input": {
      "type": "minecraft:add",
      "left": {
        "type": "minecraft:mul",
        "left": {
          "type": "minecraft:sub",
          "left": {
            "type": "minecraft:div",
            "left": 0.2734375,
            "right": "minecraft:overworld/factor"
          },
          "right": "minecraft:overworld/offset"
        },
        "right": -128.0
      },
      "right": 128.0
    },
    "max": 320.0,
    "min": -40.0
  }
}
EOF
fi

if [ ! -f "${DF_NS_DIR}/vanilla_final_density.json" ]; then
  cat > "${DF_NS_DIR}/vanilla_final_density.json" <<'EOF'
{
  "type": "minecraft:add",
  "left": {
    "type": "minecraft:min",
    "left": {
      "type": "minecraft:squeeze",
      "input": {
        "type": "minecraft:upscale",
        "input": {
          "type": "minecraft:mul",
          "left": {
            "type": "minecraft:blend_density",
            "input": {
              "type": "minecraft:lerp",
              "alpha": {
                "type": "minecraft:gradient",
                "axis": "y",
                "from_coordinate": -64,
                "from_value": 0.0,
                "to_coordinate": -40,
                "to_value": 1.0
              },
              "first": 0.1171875,
              "second": {
                "type": "minecraft:lerp",
                "alpha": {
                  "type": "minecraft:gradient",
                  "axis": "y",
                  "from_coordinate": 240,
                  "from_value": 1.0,
                  "to_coordinate": 256,
                  "to_value": 0.0
                },
                "first": -0.078125,
                "second": {
                  "type": "minecraft:range_choice",
                  "input": "minecraft:overworld/sloped_cheese",
                  "max_exclusive": 1.5625,
                  "min_inclusive": -1000000.0,
                  "when_in_range": {
                    "type": "minecraft:min",
                    "left": "minecraft:overworld/sloped_cheese",
                    "right": {
                      "type": "minecraft:mul",
                      "left": "minecraft:overworld/caves/entrances",
                      "right": 5.0
                    }
                  },
                  "when_out_of_range": {
                    "type": "minecraft:max",
                    "left": {
                      "type": "minecraft:min",
                      "left": {
                        "type": "minecraft:min",
                        "left": {
                          "type": "minecraft:add",
                          "left": {
                            "type": "minecraft:mul",
                            "left": {
                              "type": "minecraft:square",
                              "input": {
                                "type": "minecraft:noise",
                                "noise": "minecraft:cave_layer",
                                "xz_scale": 1.0,
                                "y_scale": 8.0
                              }
                            },
                            "right": 4.0
                          },
                          "right": {
                            "type": "minecraft:add",
                            "left": {
                              "type": "minecraft:clamp",
                              "input": {
                                "type": "minecraft:add",
                                "left": {
                                  "type": "minecraft:noise",
                                  "noise": "minecraft:cave_cheese",
                                  "xz_scale": 1.0,
                                  "y_scale": 0.6666666666666666
                                },
                                "right": 0.27
                              },
                              "max": 1.0,
                              "min": -1.0
                            },
                            "right": {
                              "type": "minecraft:clamp",
                              "input": {
                                "type": "minecraft:add",
                                "left": {
                                  "type": "minecraft:mul",
                                  "left": "minecraft:overworld/sloped_cheese",
                                  "right": -0.64
                                },
                                "right": 1.5
                              },
                              "max": 0.5,
                              "min": 0.0
                            }
                          }
                        },
                        "right": "minecraft:overworld/caves/entrances"
                      },
                      "right": {
                        "type": "minecraft:add",
                        "left": "minecraft:overworld/caves/spaghetti_2d",
                        "right": "minecraft:overworld/caves/spaghetti_roughness_function"
                      }
                    },
                    "right": {
                      "type": "minecraft:range_choice",
                      "input": "minecraft:overworld/caves/pillars",
                      "max_exclusive": 0.03,
                      "min_inclusive": -1000000.0,
                      "when_in_range": -1000000.0,
                      "when_out_of_range": "minecraft:overworld/caves/pillars"
                    }
                  }
                }
              }
            }
          },
          "right": 0.64
        },
        "x": {
          "cell_size": 4,
          "mode": "interpolate_linear"
        },
        "y": {
          "cell_size": 8,
          "mode": "interpolate_linear"
        },
        "z": {
          "cell_size": 4,
          "mode": "interpolate_linear"
        }
      }
    },
    "right": "minecraft:overworld/caves/noodle"
  },
  "right": {
    "type": "minecraft:beardifier"
  }
}
EOF
fi

# ==============================================================================
# 2. Pré-processa o arquivo .nbt (recorte circular + âncora central + ar interno)
# ==============================================================================
INNER_RADIUS="22"
TRIMMED_COLUMNS="0"
FOUNDATION_DEPTH="${LOBBY_FOUNDATION_DEPTH}"
ANCHOR_FINAL_STATE=""

PREP_OUT="$(run_helper \
  "${LOBBY_NBT_SOURCE}" \
  "${TMP_DIR}/data/${NS}/structure/${NS}.nbt" \
  "${NS}:anchor" \
  "${LOBBY_CLEAR_HEIGHT}" \
  "${LOBBY_FOUNDATION_DEPTH}")"

while IFS='=' read -r k v; do
  case "$k" in
    INNER_RADIUS) INNER_RADIUS="$v" ;;
    TRIMMED_COLUMNS) TRIMMED_COLUMNS="$v" ;;
    FOUNDATION_DEPTH) FOUNDATION_DEPTH="$v" ;;
    ANCHOR_FINAL_STATE) ANCHOR_FINAL_STATE="$v" ;;
  esac
done <<< "${PREP_OUT}"

START_HEIGHT_ABS=$(( -FOUNDATION_DEPTH ))

# Define raios de platô e mescla
if [ -z "${LOBBY_FLAT_RADIUS}" ]; then
  FLAT_R=$((INNER_RADIUS + 1))
else
  FLAT_R="${LOBBY_FLAT_RADIUS}"
fi
BLEND_R="${LOBBY_BLEND_RADIUS}"
if [ "${BLEND_R}" -le $((FLAT_R + 12)) ]; then
  BLEND_R=$((FLAT_R + 24))
fi
CLEARING_R=$((FLAT_R + 3))
CLEARING_BLEND_R=$((CLEARING_R + 8))
BIOME_FLAT_R=$((FLAT_R + 5))
BIOME_BLEND_R=$((BLEND_R + 18))
SAMPLE_R=$((FLAT_R + 1))

if [ -z "${LOBBY_SAFEZONE_RADIUS}" ]; then
  SAFE_R=$((INNER_RADIUS + 1))
else
  SAFE_R="${LOBBY_SAFEZONE_RADIUS}"
fi

# ==============================================================================
# 2b. Bioma dedicado da clareira (sem árvores, folhas, lagos ou carvers)
# ==============================================================================
CLEARING_BIOME_READY="false"
BIOME_ENTRIES="0"
BIOME_OUT="$(run_helper --build-clearing-biome \
  "${DATA_DIR}" \
  "${NS}:spawn_clearing" \
  "${TMP_DIR}/data/${NS}/worldgen/biome/spawn_clearing.json" \
  "${TMP_DIR}/data/minecraft/worldgen/world_preset/normal.json" \
  "${LOBBY_SAFEZONE_ATIVO}" || true)"

while IFS='=' read -r k v; do
  case "$k" in
    CLEARING_BIOME_READY) CLEARING_BIOME_READY="$v" ;;
    BIOME_ENTRIES) BIOME_ENTRIES="$v" ;;
  esac
done <<< "${BIOME_OUT}"

if [ "${CLEARING_BIOME_READY}" = "true" ]; then
  cat > "${MC_BIOME_TAGS}/is_overworld.json" <<EOF
{
  "replace": false,
  "values": [
    "${NS}:spawn_clearing"
  ]
}
EOF
else
  rm -rf "${TMP_DIR}/data/${NS}/worldgen/biome" "${TMP_DIR}/data/minecraft/worldgen/world_preset" "${MC_BIOME_TAGS}"
fi

# ==============================================================================
# 3. pack.mcmeta (compatível com Minecraft 26.3+)
# ==============================================================================
cat > "${TMP_DIR}/pack.mcmeta" <<EOF
{
  "pack": {
    "description": "Worldgen Lobby no Spawn (${NS})",
    "min_format": ${PACK_FORMAT},
    "max_format": ${PACK_FORMAT}
  }
}
EOF

# ==============================================================================
# 4. Funções de densidade (moldam o terreno circularmente ANTES dos blocos)
# ==============================================================================

# Distância horizontal 2D a partir de (0, 0)
cat > "${DF_NS_DIR}/dist_2d.json" <<'EOF'
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:slice",
    "axis": "y",
    "coordinate": 0,
    "input": {
      "type": "minecraft:distance_to_point",
      "point": [0, 0, 0],
      "metric": "euclidean"
    }
  }
}
EOF

# Curva S (smoothstep Hermite) de mescla do relevo: 0 em r <= FLAT_R, 1 em r >= BLEND_R
cat > "${DF_NS_DIR}/blend_alpha.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:spline",
    "spline": {
      "coordinate": "${NS}:dist_2d",
      "points": [
        { "location": ${FLAT_R}.0, "value": 0.0, "derivative": 0.0 },
        { "location": ${BLEND_R}.0, "value": 1.0, "derivative": 0.0 }
      ]
    }
  }
}
EOF

# Curva S para transição de continentalidade/rios/bioma no entorno do spawn
cat > "${DF_NS_DIR}/biome_alpha.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:spline",
    "spline": {
      "coordinate": "${NS}:dist_2d",
      "points": [
        { "location": ${BIOME_FLAT_R}.0, "value": 0.0, "derivative": 0.0 },
        { "location": ${BIOME_BLEND_R}.0, "value": 1.0, "derivative": 0.0 }
      ]
    }
  }
}
EOF

# Garante terra firme interior em (0, 0) (sem oceano/praia) e spawn_target = 0
cat > "${DF_MC_DIR}/continents.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": {
      "type": "minecraft:clamp",
      "input": "${NS}:raw_continents",
      "min": 0.08,
      "max": 0.95
    },
    "second": "${NS}:raw_continents"
  }
}
EOF

# Afasta suavemente rios e picos extremos do centro do spawn (ridges=0.25 dentro do spawn_target)
cat > "${DF_MC_DIR}/ridges.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": 0.25,
    "second": "${NS}:raw_ridges"
  }
}
EOF

# Mantém temperature dentro de [-0.95, 0.95] perto de (0, 0) preservando o clima da seed
cat > "${DF_MC_DIR}/temperature.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": {
      "type": "minecraft:clamp",
      "input": "${NS}:raw_temperature",
      "min": -0.95,
      "max": 0.95
    },
    "second": "${NS}:raw_temperature"
  }
}
EOF

# Curva S para o bioma dedicado da clareira (0 em r <= CLEARING_R, 1 em r >= CLEARING_BLEND_R)
cat > "${DF_NS_DIR}/clearing_alpha.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:spline",
    "spline": {
      "coordinate": "${NS}:dist_2d",
      "points": [
        { "location": ${CLEARING_R}.0, "value": 0.0, "derivative": 0.0 },
        { "location": ${CLEARING_BLEND_R}.0, "value": 1.0, "derivative": 0.0 }
      ]
    }
  }
}
EOF

# Direciona a superfície (y >= 40) dentro de CLEARING_R para o bioma dedicado
# ${NS}:spawn_clearing (humidity=-1.85 — zero árvores, folhas, lagos ou carvers)
# mantendo y < 40 (incluindo y=0 do NoiseSpawnFinder) em [-0.95, 0.95] para fitness=0.
if [ "${CLEARING_BIOME_READY}" = "true" ]; then
  cat > "${DF_MC_DIR}/vegetation.json" <<EOF
{
  "type": "minecraft:range_choice",
  "input": "minecraft:y",
  "min_inclusive": 40.0,
  "max_exclusive": 4096.0,
  "when_in_range": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:clearing_alpha",
    "first": -1.85,
    "second": {
      "type": "minecraft:lerp",
      "alpha": "${NS}:biome_alpha",
      "first": {
        "type": "minecraft:clamp",
        "input": "${NS}:raw_vegetation",
        "min": -0.65,
        "max": -0.45
      },
      "second": "${NS}:raw_vegetation"
    }
  },
  "when_out_of_range": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": {
      "type": "minecraft:clamp",
      "input": "${NS}:raw_vegetation",
      "min": -0.95,
      "max": 0.95
    },
    "second": "${NS}:raw_vegetation"
  }
}
EOF
else
  cat > "${DF_MC_DIR}/vegetation.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": {
      "type": "minecraft:clamp",
      "input": "${NS}:raw_vegetation",
      "min": -0.65,
      "max": -0.45
    },
    "second": "${NS}:raw_vegetation"
  }
}
EOF
fi

# Suaviza a erosão no entorno imediato de (0, 0) (relevo suave de planície/clareira)
# e retoma 100% as montanhas/vales originais da seed fora do raio
cat > "${DF_MC_DIR}/erosion.json" <<EOF
{
  "type": "minecraft:cache",
  "input": {
    "type": "minecraft:lerp",
    "alpha": "${NS}:biome_alpha",
    "first": {
      "type": "minecraft:clamp",
      "input": "${NS}:raw_erosion",
      "min": 0.05,
      "max": 0.45
    },
    "second": "${NS}:raw_erosion"
  }
}
EOF

# Altitude dinâmica do lobby: média de 5 pontos do relevo ao redor de (0,0),
# arredondada para inteiro e limitada em [LOBBY_MIN_Y, LOBBY_MAX_Y] (sempre acima da água Y=63)
cat > "${DF_NS_DIR}/target_y.json" <<EOF
{
  "type": "minecraft:clamp",
  "min": ${LOBBY_MIN_Y}.0,
  "max": ${LOBBY_MAX_Y}.0,
  "input": {
    "type": "minecraft:round",
    "multiple": 1.0,
    "input": {
      "type": "minecraft:mul",
      "right": 0.2,
      "left": {
        "type": "minecraft:add",
        "left": {
          "type": "minecraft:add",
          "left": {
            "type": "minecraft:add",
            "left": {
              "type": "minecraft:add",
              "left": {
                "type": "minecraft:slice",
                "axis": "x",
                "coordinate": 0,
                "input": {
                  "type": "minecraft:slice",
                  "axis": "z",
                  "coordinate": 0,
                  "input": "${NS}:raw_preliminary_surface_level"
                }
              },
              "right": {
                "type": "minecraft:slice",
                "axis": "x",
                "coordinate": ${SAMPLE_R},
                "input": {
                  "type": "minecraft:slice",
                  "axis": "z",
                  "coordinate": 0,
                  "input": "${NS}:raw_preliminary_surface_level"
                }
              }
            },
            "right": {
              "type": "minecraft:slice",
              "axis": "x",
              "coordinate": -${SAMPLE_R},
              "input": {
                "type": "minecraft:slice",
                "axis": "z",
                "coordinate": 0,
                "input": "${NS}:raw_preliminary_surface_level"
              }
            }
          },
          "right": {
            "type": "minecraft:slice",
            "axis": "x",
            "coordinate": 0,
            "input": {
              "type": "minecraft:slice",
              "axis": "z",
              "coordinate": ${SAMPLE_R},
              "input": "${NS}:raw_preliminary_surface_level"
            }
          }
        },
        "right": {
          "type": "minecraft:slice",
          "axis": "x",
          "coordinate": 0,
          "input": {
            "type": "minecraft:slice",
            "axis": "z",
            "coordinate": -${SAMPLE_R},
            "input": "${NS}:raw_preliminary_surface_level"
          }
        }
      }
    }
  }
}
EOF

# Mantém preliminary_surface_level coerente com o platô/rampa para o SurfaceSystem aplicar
# grama/areia/neve corretamente sem deixar pedra exposta em encostas suavizadas
cat > "${DF_MC_DIR}/preliminary_surface_level.json" <<EOF
{
  "type": "minecraft:lerp",
  "alpha": "${NS}:blend_alpha",
  "first": "${NS}:target_y",
  "second": "${NS}:raw_preliminary_surface_level"
}
EOF

# Densidade do platô plano: sólido em y <= target_y, ar em y >= target_y + 1
cat > "${DF_NS_DIR}/flat_density.json" <<EOF
{
  "type": "minecraft:clamp",
  "min": -1.0,
  "max": 1.0,
  "input": {
    "type": "minecraft:mul",
    "right": 0.25,
    "left": {
      "type": "minecraft:sub",
      "left": {
        "type": "minecraft:add",
        "left": "${NS}:target_y",
        "right": 0.5
      },
      "right": "minecraft:y"
    }
  }
}
EOF

# Combina mescla horizontal com restauração de cavernas profundas (y < target_y - 12..28)
cat > "${DF_NS_DIR}/effective_alpha.json" <<EOF
{
  "type": "minecraft:max",
  "left": "${NS}:blend_alpha",
  "right": {
    "type": "minecraft:clamp",
    "min": 0.0,
    "max": 1.0,
    "input": {
      "type": "minecraft:div",
      "right": 16.0,
      "left": {
        "type": "minecraft:sub",
        "left": {
          "type": "minecraft:sub",
          "left": "${NS}:target_y",
          "right": 12.0
        },
        "right": "minecraft:y"
      }
    }
  }
}
EOF

# final_density do Overworld: platô circular na altitude target_y mesclando suavemente no terreno vanilla
cat > "${DF_MC_DIR}/final_density.json" <<EOF
{
  "type": "minecraft:lerp",
  "alpha": "${NS}:effective_alpha",
  "first": "${NS}:flat_density",
  "second": "${NS}:vanilla_final_density"
}
EOF

# ==============================================================================
# 5. Template Pool, Structure (Jigsaw) e Structure Set (dimension_origin)
# ==============================================================================
cat > "${TMP_DIR}/data/${NS}/worldgen/template_pool/${NS}.json" <<EOF
{
  "fallback": "minecraft:empty",
  "elements": [
    {
      "weight": 1,
      "element": {
        "element_type": "minecraft:single_pool_element",
        "location": "${NS}:${NS}",
        "processors": "minecraft:empty",
        "projection": "rigid"
      }
    }
  ]
}
EOF

if [ "${LOBBY_SAFEZONE_ATIVO,,}" = "true" ]; then
  SPAWN_OVERRIDES_JSON='{
    "monster": {
      "bounding_box": "full",
      "spawns": []
    }
  }'
else
  SPAWN_OVERRIDES_JSON='{}'
fi

cat > "${TMP_DIR}/data/${NS}/worldgen/structure/${NS}.json" <<EOF
{
  "type": "minecraft:jigsaw",
  "biomes": "#minecraft:is_overworld",
  "step": "top_layer_modification",
  "spawn_overrides": ${SPAWN_OVERRIDES_JSON},
  "terrain_adaptation": "none",
  "start_pool": "${NS}:${NS}",
  "start_jigsaw_name": "${NS}:anchor",
  "size": 1,
  "start_height": {
    "absolute": ${START_HEIGHT_ABS}
  },
  "project_start_to_heightmap": "OCEAN_FLOOR_WG",
  "max_distance_from_center": 80,
  "use_expansion_hack": false
}
EOF

cat > "${TMP_DIR}/data/${NS}/worldgen/structure_set/${NS}.json" <<EOF
{
  "structures": [
    {
      "structure": "${NS}:${NS}",
      "weight": 1
    }
  ],
  "placement": {
    "type": "minecraft:dimension_origin"
  }
}
EOF

# ==============================================================================
# 6. Tags e Funções: Safe Zone
# ==============================================================================
cat > "${ENTITY_TAGS}/hostile_mobs.json" <<'EOF'
{
  "replace": false,
  "values": [
    "#minecraft:raiders",
    "minecraft:zombie",
    "minecraft:zombie_villager",
    "minecraft:drowned",
    "minecraft:husk",
    "minecraft:zombified_piglin",
    "minecraft:zoglin",
    "minecraft:skeleton",
    "minecraft:stray",
    "minecraft:wither_skeleton",
    "minecraft:creeper",
    "minecraft:spider",
    "minecraft:cave_spider",
    "minecraft:enderman",
    "minecraft:slime",
    "minecraft:phantom",
    "minecraft:silverfish",
    "minecraft:endermite",
    "minecraft:vex",
    "minecraft:blaze",
    "minecraft:ghast",
    "minecraft:magma_cube",
    "minecraft:hoglin",
    "minecraft:piglin_brute",
    "minecraft:warden",
    "minecraft:shulker",
    "minecraft:guardian",
    "minecraft:elder_guardian",
    "minecraft:wither",
    "minecraft:ender_dragon",
    { "id": "minecraft:bogged", "required": false },
    { "id": "minecraft:breeze", "required": false },
    { "id": "minecraft:creaking", "required": false },
    { "id": "minecraft:parched", "required": false },
    { "id": "minecraft:frostbite", "required": false }
  ]
}
EOF

# Coleta nicks de admins (OPS do .env + LOBBY_ADMINS + /data/ops.json)
declare -A ADMIN_SEEN=()
ADMIN_LIST=()
add_admin_nick() {
  local raw="$1"
  local nick="${raw#"${raw%%[![:space:]]*}"}"
  nick="${nick%"${nick##*[![:space:]]}"}"
  if [[ "$nick" =~ ^[A-Za-z0-9_]{1,32}$ ]] && [ -z "${ADMIN_SEEN[$nick]+x}" ]; then
    ADMIN_SEEN["$nick"]=1
    ADMIN_LIST+=("$nick")
  fi
}

while IFS= read -r nick; do
  [ -n "$nick" ] && add_admin_nick "$nick"
done <<< "$(run_helper --read-ops "${DATA_DIR}" || true)"

for raw_list in "${OPS}" "${LOBBY_ADMINS}"; do
  IFS=$',;\n\t ' read -r -a parts <<< "${raw_list}"
  for item in "${parts[@]}"; do
    [ -n "$item" ] && add_admin_nick "$item"
  done
done

{
  echo "# Sincroniza tags lobby_admin a partir de OPS, LOBBY_ADMINS e ops.json"
  echo "# Também é possível liberar/remover admins em tempo real com: /tag <nick> add lobby_admin"
  for nick in "${ADMIN_LIST[@]}"; do
    echo "tag @a[name=${nick},tag=!lobby_admin] add lobby_admin"
  done
} > "${FN_DIR}/sync_admins.mcfunction"

# Localizador de fallback do centro (caso o marcador ainda não exista, ex.: mundo já criado)
{
  echo "# Procura o beacon central em (0, y, 0) e cria o marcador lobby_center"
  for ((y = LOBBY_MIN_Y; y <= LOBBY_MAX_Y + 2; y++)); do
    echo "execute in minecraft:overworld unless entity @e[type=minecraft:marker,tag=lobby_center] if loaded 0 ${y} 0 if block 0 ${y} 0 minecraft:beacon run summon minecraft:marker 0.5 ${y} 0.5 {Tags:[\"lobby_center\"]}"
  done
} > "${FN_DIR}/find_beacon.mcfunction"

cat > "${FN_DIR}/ensure_center.mcfunction" <<EOF
execute in minecraft:overworld unless entity @e[type=minecraft:marker,tag=lobby_center] run function ${NS}:find_beacon
EOF

cat > "${FN_DIR}/protect_enter.mcfunction" <<'EOF'
tag @s add lobby_was_survival
gamemode adventure @s
EOF

cat > "${FN_DIR}/protect_leave.mcfunction" <<'EOF'
gamemode survival @s
tag @s remove lobby_was_survival
EOF

cat > "${FN_DIR}/team_enter.mcfunction" <<'EOF'
team join lobby_safe @s
tag @s add lobby_in_team
EOF

cat > "${FN_DIR}/team_leave.mcfunction" <<'EOF'
team leave @s
tag @s remove lobby_in_team
EOF

cat > "${PRED_DIR}/needs_food.json" <<'EOF'
{
  "type": "minecraft:entity_properties",
  "entity": "this",
  "predicate": {
    "minecraft:type_specific/player": {
      "food": {
        "level": {
          "max": 19
        },
        "saturation": {
          "max": 1.0
        }
      }
    }
  }
}
EOF

cat > "${FN_DIR}/safezone_at_center.mcfunction" <<EOF
tag @a[distance=..${SAFE_R}] add lobby_in_zone
effect give @a[distance=..${SAFE_R}] minecraft:resistance 2 4 true
effect give @a[distance=..${SAFE_R}] minecraft:fire_resistance 2 0 true
effect give @a[distance=..${SAFE_R}] minecraft:water_breathing 2 0 true
effect give @a[distance=..${SAFE_R},predicate=${NS}:needs_food] minecraft:saturation 1 0 true
execute as @a[distance=..${SAFE_R},team=] run function ${NS}:team_enter
execute as @a[distance=..${SAFE_R},gamemode=survival,tag=!lobby_admin] run function ${NS}:protect_enter
execute as @e[type=#${NS}:hostile_mobs,distance=..${SAFE_R}] run tp @s ~ -1000 ~
EOF

SZ_PREFIX=$(esc_json "$LOBBY_SAFEZONE_PREFIX")
SZ_ENTRAR_T=$(esc_json "$LOBBY_SAFEZONE_ENTRAR_TITULO")
SZ_ENTRAR_S=$(esc_json "$LOBBY_SAFEZONE_ENTRAR_SUBTITULO")
SZ_ENTRAR_M=$(esc_json "$LOBBY_SAFEZONE_ENTRAR_MSG")
SZ_SAIR_T=$(esc_json "$LOBBY_SAFEZONE_SAIR_TITULO")
SZ_SAIR_S=$(esc_json "$LOBBY_SAFEZONE_SAIR_SUBTITULO")
SZ_SAIR_M=$(esc_json "$LOBBY_SAFEZONE_SAIR_MSG")

SZ_CHAT_PREFIX="{\"text\":\"[\",\"color\":\"dark_gray\"},{\"text\":\"${SZ_PREFIX}\",\"color\":\"${LOBBY_SAFEZONE_COLOR_PREFIX}\",\"bold\":true},{\"text\":\"] \",\"color\":\"dark_gray\"}"

if [ "${LOBBY_SAFEZONE_MSG_ATIVO,,}" = "true" ]; then
  cat > "${FN_DIR}/zone_enter.mcfunction" <<EOF
execute unless score #fechando aviso matches 1 run tellraw @s [${SZ_CHAT_PREFIX},{"text":"${SZ_ENTRAR_M}","color":"${LOBBY_SAFEZONE_COLOR_ENTRAR_MSG}"}]
execute unless score #fechando aviso matches 1 if entity @s[tag=lobby_seen_once] run title @s times 5 40 10
execute unless score #fechando aviso matches 1 if entity @s[tag=lobby_seen_once] run title @s subtitle {"text":"${SZ_ENTRAR_S}","color":"${LOBBY_SAFEZONE_COLOR_ENTRAR_SUBTITULO}"}
execute unless score #fechando aviso matches 1 if entity @s[tag=lobby_seen_once] run title @s title {"text":"${SZ_ENTRAR_T}","color":"${LOBBY_SAFEZONE_COLOR_ENTRAR_TITULO}","bold":true}
execute unless score #fechando aviso matches 1 if entity @s[tag=lobby_seen_once] run playsound ${LOBBY_SAFEZONE_SOUND_ENTRAR} master @s ~ ~ ~ 0.8 1.2
tag @s add lobby_was_in_zone
tag @s add lobby_seen_once
EOF

  cat > "${FN_DIR}/zone_leave.mcfunction" <<EOF
execute unless score #fechando aviso matches 1 run tellraw @s [${SZ_CHAT_PREFIX},{"text":"${SZ_SAIR_M}","color":"${LOBBY_SAFEZONE_COLOR_SAIR_MSG}"}]
execute unless score #fechando aviso matches 1 run title @s times 5 40 10
execute unless score #fechando aviso matches 1 run title @s subtitle {"text":"${SZ_SAIR_S}","color":"${LOBBY_SAFEZONE_COLOR_SAIR_SUBTITULO}"}
execute unless score #fechando aviso matches 1 run title @s title {"text":"${SZ_SAIR_T}","color":"${LOBBY_SAFEZONE_COLOR_SAIR_TITULO}","bold":true}
execute unless score #fechando aviso matches 1 run playsound ${LOBBY_SAFEZONE_SOUND_SAIR} master @s ~ ~ ~ 0.8 0.9
tag @s remove lobby_was_in_zone
tag @s add lobby_seen_once
EOF
else
  cat > "${FN_DIR}/zone_enter.mcfunction" <<'EOF'
tag @s add lobby_was_in_zone
tag @s add lobby_seen_once
EOF

  cat > "${FN_DIR}/zone_leave.mcfunction" <<'EOF'
tag @s remove lobby_was_in_zone
tag @s add lobby_seen_once
EOF
fi

cat > "${FN_DIR}/safezone_tick.mcfunction" <<EOF
function ${NS}:sync_admins
tag @a[tag=lobby_in_zone] remove lobby_in_zone
execute in minecraft:overworld as @e[type=minecraft:marker,tag=lobby_center,limit=1] at @s run function ${NS}:safezone_at_center
execute as @a[tag=lobby_in_zone,tag=!lobby_was_in_zone] at @s run function ${NS}:zone_enter
execute as @a[tag=lobby_was_in_zone,tag=!lobby_in_zone] at @s run function ${NS}:zone_leave
execute as @a[tag=lobby_was_survival,tag=!lobby_in_zone] run function ${NS}:protect_leave
execute as @a[tag=lobby_was_survival,tag=lobby_admin] run function ${NS}:protect_leave
execute as @a[tag=lobby_in_team,tag=!lobby_in_zone] run function ${NS}:team_leave
EOF

cat > "${FN_DIR}/load.mcfunction" <<EOF
scoreboard objectives add lobby_sys dummy
scoreboard objectives add aviso dummy
scoreboard players set #tick_div lobby_sys 0
team add lobby_safe
team modify lobby_safe friendlyFire false
function ${NS}:sync_admins
EOF

{
  echo "scoreboard players add #tick_div lobby_sys 1"
  echo "execute if score #tick_div lobby_sys matches 4.. run scoreboard players set #tick_div lobby_sys 0"
  echo "execute if score #tick_div lobby_sys matches 0 run function ${NS}:ensure_center"
  if [ "${LOBBY_SAFEZONE_ATIVO,,}" = "true" ]; then
    echo "execute if score #tick_div lobby_sys matches 0 run function ${NS}:safezone_tick"
  else
    # Se a Safe Zone foi desligada no .env, restaura jogadores que ainda estavam protegidos
    echo "execute as @a[tag=lobby_was_survival] run function ${NS}:protect_leave"
    echo "execute as @a[tag=lobby_in_team] run function ${NS}:team_leave"
    echo "tag @a[tag=lobby_was_in_zone] remove lobby_was_in_zone"
  fi
} > "${FN_DIR}/tick.mcfunction"

echo "{\"values\":[\"${NS}:load\"]}" > "${MC_FN_TAGS}/load.json"
echo "{\"values\":[\"${NS}:tick\"]}" > "${MC_FN_TAGS}/tick.json"

# ==============================================================================
# 7. Instalação atômica em ${WORLD_DIR}/datapacks/${NS}
# ==============================================================================
mkdir -p "${WORLD_DIR}/datapacks"
rm -rf "${DATAPACK_DIR}" "${LEGACY_DIR}"
mv "${TMP_DIR}" "${DATAPACK_DIR}"
trap - EXIT
chmod -R a+rX "${DATAPACK_DIR}"

echo "[${NS}] Datapack gerado em ${DATAPACK_DIR} (pack_format=${PACK_FORMAT}, flat_r=${FLAT_R}, blend_r=${BLEND_R}, clearing_biome=${CLEARING_BIOME_READY}[${BIOME_ENTRIES}], safe_r=${SAFE_R}, safezone=${LOBBY_SAFEZONE_ATIVO}, admins=${#ADMIN_LIST[@]}, min_y=${LOBBY_MIN_Y}, max_y=${LOBBY_MAX_Y}, recortadas=${TRIMMED_COLUMNS} cols, âncora=${ANCHOR_FINAL_STATE})"
