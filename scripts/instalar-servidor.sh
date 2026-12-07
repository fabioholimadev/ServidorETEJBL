#!/usr/bin/env bash
# Instala um servidor de Minecraft (Paper + Geyser + Floodgate) numa VM Ubuntu da Oracle Cloud (ARM ou x86).
# Feito para jogar só no Bedrock (celular, Windows, console), pela porta UDP 19132. Ninguém precisa ter o Java:
# o Paper só roda por dentro, porque o servidor oficial do Bedrock não tem versão para ARM.
# - Instala Java 25, tmux, jq e cron
# - Baixa a versão estável mais recente do Paper, do Geyser e do Floodgate
# - Cria o serviço systemd "minecraft" (liga no boot e reinicia sozinho se cair)
# - Abre a porta 25565 no iptables do Ubuntu
# - Instala o comando "mc" e o backup diário
#
# Uso (dentro da VM):
#   sudo bash instalar-servidor.sh
# Variáveis opcionais:
#   MEMORIA=8G          RAM do Minecraft (padrão 8G, bom para VM de 12 GB)
#   VERSAO=1.21.11      versão do Minecraft (padrão: a mais nova com build estável)
#   PORTA=25565         porta interna do Paper (TCP)
#   ABRIR_JAVA=sim      também deixa jogadores Java entrarem (abre a porta TCP no firewall)
#   PORTA_BEDROCK=19132 porta dos jogadores Bedrock (UDP)
#   ACEITO_EULA=sim     pula a pergunta da EULA da Mojang
set -euo pipefail

MEMORIA="${MEMORIA:-8G}"
VERSAO="${VERSAO:-}"
PORTA="${PORTA:-25565}"
PORTA_BEDROCK="${PORTA_BEDROCK:-19132}"
USUARIO="minecraft"
PASTA="/opt/minecraft"
SERVIDOR="$PASTA/servidor"
BACKUPS="$PASTA/backups"
USER_AGENT="ServidorETEJBL-instalador/1.0 (https://github.com/fabioholimadev/ServidorETEJBL)"
DIR_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $EUID -ne 0 ]]; then
  echo "Rode com sudo: sudo bash $0" >&2
  exit 1
fi

echo "==> Atualizando o sistema e instalando dependências (pode levar alguns minutos)"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
echo "iptables-persistent iptables-persistent/autosave_v4 boolean true" | debconf-set-selections
echo "iptables-persistent iptables-persistent/autosave_v6 boolean true" | debconf-set-selections
apt-get update -y
apt-get upgrade -y
apt-get install -y curl jq tmux cron iptables-persistent openjdk-25-jre-headless

echo "==> Ajustando o fuso horário para America/Sao_Paulo (backups no horário do Brasil)"
timedatectl set-timezone America/Sao_Paulo || true

echo "==> Criando o usuário '$USUARIO' e as pastas"
id "$USUARIO" &>/dev/null || useradd --system --home "$PASTA" --shell /bin/bash "$USUARIO"
mkdir -p "$SERVIDOR" "$BACKUPS"

echo "==> Descobrindo a versão do Paper"
api() { curl -fsSL -H "User-Agent: $USER_AGENT" "$1"; }
if [[ -n "$VERSAO" ]]; then
  CANDIDATAS="$VERSAO"
else
  CANDIDATAS="$(api https://fill.papermc.io/v3/projects/paper | jq -r '.versions | to_entries[] | .value[]')"
fi
URL=""
for v in $CANDIDATAS; do
  URL="$(api "https://fill.papermc.io/v3/projects/paper/versions/$v/builds" \
    | jq -r 'first(.[] | select(.channel == "STABLE") | .downloads."server:default".url) // empty' || true)"
  if [[ -n "$URL" ]]; then VERSAO="$v"; break; fi
done
if [[ -z "$URL" ]]; then
  echo "Não achei build estável do Paper. Tente de novo mais tarde ou defina VERSAO=..." >&2
  exit 1
fi
echo "    Paper $VERSAO"
curl -fL -H "User-Agent: $USER_AGENT" -o "$SERVIDOR/paper.jar" "$URL"

echo "==> Baixando Geyser e Floodgate (para jogadores Bedrock)"
install -m 755 "$DIR_SCRIPT/atualizar-plugins.sh" /usr/local/bin/mc-atualizar-plugins
SEM_REINICIO=1 /usr/local/bin/mc-atualizar-plugins

echo "==> EULA da Mojang"
if [[ "${ACEITO_EULA:-}" != "sim" ]]; then
  echo "Para rodar o servidor você precisa aceitar a EULA do Minecraft: https://aka.ms/MinecraftEULA"
  read -r -p "Você aceita? (digite sim): " resp
  [[ "$resp" == "sim" ]] || { echo "EULA não aceita. Instalação interrompida."; exit 1; }
fi
echo "eula=true" > "$SERVIDOR/eula.txt"

if [[ ! -f "$SERVIDOR/server.properties" ]]; then
  cat > "$SERVIDOR/server.properties" <<EOF
server-port=$PORTA
motd=Servidor dos amigos
max-players=10
view-distance=8
simulation-distance=6
white-list=true
enforce-whitelist=true
online-mode=true
EOF
fi

echo "==> Criando o script de inicialização"
# Flags recomendadas pela comunidade do Paper (Aikar). AlwaysPreTouch reserva a RAM de verdade,
# o que também mantém a memória acima de 20% e ajuda a Oracle a não considerar a VM ociosa.
cat > "$SERVIDOR/iniciar.sh" <<EOF
#!/usr/bin/env bash
cd "$SERVIDOR"
exec java -Xms$MEMORIA -Xmx$MEMORIA \\
  -XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200 \\
  -XX:+UnlockExperimentalVMOptions -XX:+DisableExplicitGC -XX:+AlwaysPreTouch \\
  -XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40 -XX:G1HeapRegionSize=8M \\
  -XX:G1ReservePercent=20 -XX:G1HeapWastePercent=5 -XX:G1MixedGCCountTarget=4 \\
  -XX:InitiatingHeapOccupancyPercent=15 -XX:G1MixedGCLiveThresholdPercent=90 \\
  -XX:G1RSetUpdatingPauseIntervalMillis=100 -XX:SurvivorRatio=32 \\
  -XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1 \\
  -jar paper.jar --nogui
EOF
chmod +x "$SERVIDOR/iniciar.sh"
chown -R "$USUARIO:$USUARIO" "$PASTA"

echo "==> Criando o serviço systemd 'minecraft'"
cat > /etc/systemd/system/minecraft.service <<EOF
[Unit]
Description=Servidor de Minecraft (Paper)
After=network-online.target
Wants=network-online.target

[Service]
Type=forking
User=$USUARIO
WorkingDirectory=$SERVIDOR
ExecStart=/usr/bin/tmux new-session -d -s minecraft $SERVIDOR/iniciar.sh
ExecStop=/usr/bin/tmux send-keys -t minecraft "stop" Enter
ExecStop=/bin/bash -c 'for i in \$(seq 1 60); do /usr/bin/tmux has-session -t minecraft 2>/dev/null || exit 0; sleep 1; done'
Restart=always
RestartSec=15
TimeoutStopSec=90

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable minecraft

echo "==> Abrindo a porta $PORTA_BEDROCK/udp (Bedrock) no iptables"
abrir_porta() { # $1 = tcp|udp, $2 = porta
  if ! iptables -C INPUT -p "$1" --dport "$2" -j ACCEPT 2>/dev/null; then
    local pos
    pos="$(iptables -L INPUT --line-numbers -n | awk '/REJECT/ {print $1; exit}')"
    if [[ -n "$pos" ]]; then
      iptables -I INPUT "$pos" -p "$1" --dport "$2" -j ACCEPT
    else
      iptables -A INPUT -p "$1" --dport "$2" -j ACCEPT
    fi
  fi
}
abrir_porta udp "$PORTA_BEDROCK"
[[ "${ABRIR_JAVA:-}" == "sim" ]] && abrir_porta tcp "$PORTA"
netfilter-persistent save

echo "==> Instalando o comando 'mc' e o backup diário"
install -m 755 "$DIR_SCRIPT/mc" /usr/local/bin/mc
install -m 755 "$DIR_SCRIPT/backup.sh" /usr/local/bin/mc-backup
echo "0 5 * * * root /usr/local/bin/mc-backup >> /var/log/mc-backup.log 2>&1" > /etc/cron.d/minecraft-backup
# Celulares e consoles atualizam o Bedrock sozinhos, então o Geyser precisa acompanhar: atualiza toda segunda às 05:30
echo "30 5 * * 1 root /usr/local/bin/mc-atualizar-plugins >> /var/log/mc-plugins.log 2>&1" > /etc/cron.d/minecraft-plugins
chmod 644 /etc/cron.d/minecraft-backup /etc/cron.d/minecraft-plugins

echo "==> Ligando o servidor"
systemctl restart minecraft

IP="$(curl -fsS https://ifconfig.me 2>/dev/null || echo SEU_IP)"
cat <<EOF

Pronto! Paper $VERSAO instalado em $SERVIDOR com $MEMORIA de RAM.
O primeiro início gera o mundo e leva 1 a 3 minutos.

  Endereço para os amigos (Bedrock): servidor $IP  porta $PORTA_BEDROCK
  Ver o console:           mc console   (para sair sem desligar: Ctrl+B e depois D)
  Liberar um amigo:        mc cmd "fwhitelist add GamertagDoAmigo"
  Atualizar Geyser agora:  mc atualizar   (automático toda segunda às 05:30)
  Status / logs:           mc status   |   mc logs
  Backup agora:            sudo mc-backup   (automático todo dia às 05:00)

Lembre de liberar também a porta $PORTA_BEDROCK UDP na Security List do painel da Oracle.
EOF
