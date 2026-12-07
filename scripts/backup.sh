#!/usr/bin/env bash
# Backup do servidor de Minecraft: pausa o salvamento, compacta a pasta e mantém os últimos N backups.
# Uso: sudo mc-backup     (o instalador agenda todo dia às 05:00)
set -euo pipefail
SERVIDOR="/opt/minecraft/servidor"
BACKUPS="/opt/minecraft/backups"
MANTER="${MANTER:-7}"
USUARIO="minecraft"
ARQUIVO="$BACKUPS/mundo-$(date +%Y-%m-%d_%H%M).tar.gz"

enviar() { sudo -u "$USUARIO" tmux send-keys -t minecraft "$1" Enter 2>/dev/null || true; }
rodando() { sudo -u "$USUARIO" tmux has-session -t minecraft 2>/dev/null; }

mkdir -p "$BACKUPS"
if rodando; then
  enviar "say Backup começando, pode travar por alguns segundos"
  enviar "save-off"
  enviar "save-all flush"
  sleep 10
fi

trap 'rodando && enviar "save-on"' EXIT
tar -czf "$ARQUIVO" -C "$SERVIDOR" --exclude='./logs' --exclude='./cache' --exclude='./libraries' --exclude='./versions' .
chown "$USUARIO:$USUARIO" "$ARQUIVO"

if rodando; then
  enviar "save-on"
  enviar "say Backup concluído"
fi
trap - EXIT

# Apaga os backups mais antigos, mantendo só os $MANTER mais recentes
ls -1t "$BACKUPS"/mundo-*.tar.gz 2>/dev/null | tail -n +$((MANTER + 1)) | xargs -r rm -f
echo "$(date '+%F %T') backup salvo: $ARQUIVO ($(du -h "$ARQUIVO" | cut -f1))"
