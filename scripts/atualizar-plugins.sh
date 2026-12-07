#!/usr/bin/env bash
# Baixa as versões mais novas do Geyser e do Floodgate (plugins que deixam jogadores Bedrock entrarem)
# e reinicia o servidor se ele estiver rodando. Uso: sudo mc-atualizar-plugins
set -euo pipefail
PLUGINS="/opt/minecraft/servidor/plugins"
BASE="https://download.geysermc.org/v2/projects"
mkdir -p "$PLUGINS"
for projeto in geyser floodgate; do
  destino="$PLUGINS/${projeto^}-Spigot.jar"
  curl -fsSL -o "$destino.novo" "$BASE/$projeto/versions/latest/builds/latest/downloads/spigot"
  mv "$destino.novo" "$destino"
  echo "$(date '+%F %T') $projeto atualizado"
done
chown -R minecraft:minecraft "$PLUGINS" 2>/dev/null || true
if [[ -z "${SEM_REINICIO:-}" ]] && systemctl is-active --quiet minecraft; then
  sudo -u minecraft tmux send-keys -t minecraft "say Atualizando o suporte ao Bedrock, o servidor volta em 1 minuto" Enter || true
  sleep 5
  systemctl restart minecraft
fi
