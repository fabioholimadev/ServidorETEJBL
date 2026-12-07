#!/usr/bin/env bash
# Monta o servidor de Minecraft Bedrock inteiro a partir do Cloud Shell da Oracle.
# Cria (ou reaproveita) a rede, a máquina Ampere A1 grátis (2 OCPUs, 12 GB, Ubuntu 24.04, disco 100 GB),
# libera a porta 19132/UDP, entra na máquina por SSH e roda o instalador.
#
# Uso, colado no Cloud Shell:
#   bash <(curl -fsSL https://raw.githubusercontent.com/fabioholimadev/ServidorETEJBL/claude/project-thread-olvb8t/scripts/oracle-cloudshell.sh)
set -euo pipefail

NOME="minecraft"
OCPUS="${OCPUS:-2}"
MEMORIA_GB="${MEMORIA_GB:-12}"
DISCO_GB=100
SHAPE="VM.Standard.A1.Flex"
PORTA_BEDROCK=19132
CHAVE="$HOME/.ssh/minecraft"
REPO="https://github.com/fabioholimadev/ServidorETEJBL.git"
BRANCH="${BRANCH:-claude/project-thread-olvb8t}"
TENTATIVAS="${TENTATIVAS:-40}"   # tentativas de criar a máquina se faltar capacidade
INTERVALO="${INTERVALO:-90}"     # segundos entre tentativas

passo() { echo; echo "==> $*"; }
falha() { echo; echo "ERRO: $*" >&2; exit 1; }

command -v oci >/dev/null || falha "Rode este comando dentro do Cloud Shell da Oracle (ícone >_ no painel)."
command -v jq  >/dev/null || falha "jq não encontrado."

TENANCY="${OCI_TENANCY:-}"
if [[ -z "$TENANCY" ]]; then
  TENANCY="$(awk -F= '/^tenancy/ {gsub(/ /,"",$2); print $2; exit}' /etc/oci/config ~/.oci/config 2>/dev/null || true)"
fi
[[ -n "$TENANCY" ]] || falha "Não consegui descobrir o ID da conta (tenancy)."
C="$TENANCY"   # usa o compartimento raiz

passo "Descobrindo a região inicial (as máquinas grátis só podem ficar nela)"
REGIAO="$(oci iam region-subscription list --tenancy-id "$TENANCY" \
  --query 'data[?"is-home-region"] | [0]."region-name"' --raw-output)"
[[ -n "$REGIAO" && "$REGIAO" != "null" ]] || falha "Não consegui descobrir a região inicial."
echo "    $REGIAO"
o() { oci --region "$REGIAO" "$@"; }

passo "Preparando a chave SSH"
mkdir -p "$HOME/.ssh"
if [[ ! -f "$CHAVE" ]]; then
  ssh-keygen -t rsa -b 4096 -N "" -f "$CHAVE" -C minecraft >/dev/null
  echo "    chave nova criada em $CHAVE"
else
  echo "    usando a chave que já existe em $CHAVE"
fi

passo "Procurando uma máquina '$NOME' que já exista"
INST="$(o compute instance list --compartment-id "$C" --display-name "$NOME" \
  --query 'data[?"lifecycle-state"!=`TERMINATED` && "lifecycle-state"!=`TERMINATING`] | [0].id' --raw-output 2>/dev/null || true)"
[[ "$INST" == "null" ]] && INST=""

if [[ -n "$INST" ]]; then
  echo "    encontrada, vou reaproveitar"
  ESTADO="$(o compute instance get --instance-id "$INST" --query 'data."lifecycle-state"' --raw-output)"
  if [[ "$ESTADO" == "STOPPED" ]]; then
    o compute instance action --instance-id "$INST" --action START --wait-for-state RUNNING >/dev/null
  fi
else
  passo "Criando a rede (VCN, internet gateway e sub-rede pública)"
  VCN="$(o network vcn list --compartment-id "$C" --display-name vcn-minecraft \
    --query 'data[?"lifecycle-state"==`AVAILABLE`] | [0].id' --raw-output)"
  if [[ -z "$VCN" || "$VCN" == "null" ]]; then
    VCN="$(o network vcn create --compartment-id "$C" --cidr-blocks '["10.0.0.0/16"]' \
      --display-name vcn-minecraft --dns-label mcvcn --wait-for-state AVAILABLE \
      --query 'data.id' --raw-output)"
    IGW="$(o network internet-gateway create --compartment-id "$C" --vcn-id "$VCN" \
      --is-enabled true --display-name igw-minecraft --wait-for-state AVAILABLE \
      --query 'data.id' --raw-output)"
    RT="$(o network vcn get --vcn-id "$VCN" --query 'data."default-route-table-id"' --raw-output)"
    o network route-table update --rt-id "$RT" --force \
      --route-rules "[{\"destination\":\"0.0.0.0/0\",\"destinationType\":\"CIDR_BLOCK\",\"networkEntityId\":\"$IGW\"}]" >/dev/null
  fi
  SUB="$(o network subnet list --compartment-id "$C" --vcn-id "$VCN" --display-name subnet-minecraft \
    --query 'data[?"lifecycle-state"==`AVAILABLE`] | [0].id' --raw-output)"
  if [[ -z "$SUB" || "$SUB" == "null" ]]; then
    SUB="$(o network subnet create --compartment-id "$C" --vcn-id "$VCN" --cidr-block 10.0.0.0/24 \
      --display-name subnet-minecraft --dns-label mcsub --wait-for-state AVAILABLE \
      --query 'data.id' --raw-output)"
  fi

  passo "Procurando a imagem do Ubuntu 24.04 para ARM"
  IMG="$(o compute image list --compartment-id "$C" --operating-system "Canonical Ubuntu" \
    --operating-system-version "24.04" --shape "$SHAPE" --sort-by TIMECREATED --sort-order DESC \
    --query 'data[?!contains("display-name", `Minimal`)] | [0].id' --raw-output)"
  [[ -n "$IMG" && "$IMG" != "null" ]] || falha "Não achei a imagem do Ubuntu 24.04."

  mapfile -t ADS < <(o iam availability-domain list --compartment-id "$C" --query 'data[].name' | jq -r '.[]')

  passo "Criando a máquina ($OCPUS OCPUs, $MEMORIA_GB GB, disco $DISCO_GB GB). Se faltar capacidade, tento de novo a cada $INTERVALO segundos"
  for ((t = 1; t <= TENTATIVAS; t++)); do
    for AD in "${ADS[@]}"; do
      set +e
      SAIDA="$(o compute instance launch --compartment-id "$C" --availability-domain "$AD" \
        --shape "$SHAPE" --shape-config "{\"ocpus\":$OCPUS,\"memoryInGBs\":$MEMORIA_GB}" \
        --image-id "$IMG" --subnet-id "$SUB" --assign-public-ip true --display-name "$NOME" \
        --ssh-authorized-keys-file "$CHAVE.pub" --boot-volume-size-in-gbs "$DISCO_GB" \
        --wait-for-state RUNNING --query 'data.id' --raw-output 2>&1)"
      RC=$?
      set -e
      if [[ $RC -eq 0 ]]; then INST="$(echo "$SAIDA" | grep -o 'ocid1.instance[^" ]*' | head -1)"; break 2; fi
      if echo "$SAIDA" | grep -qi "capacity"; then
        echo "    $(date +%H:%M) tentativa $t/$TENTATIVAS em $AD: sem capacidade agora"
      elif echo "$SAIDA" | grep -qi "TooManyRequests"; then
        echo "    $(date +%H:%M) a Oracle pediu para ir mais devagar, esperando 5 minutos"
        sleep 300
      else
        echo "$SAIDA" >&2
        falha "A Oracle recusou a criação da máquina (veja a mensagem acima)."
      fi
    done
    sleep "$INTERVALO"
  done
  [[ -n "$INST" ]] || falha "A Oracle ficou sem capacidade durante todas as tentativas. Rode o mesmo comando mais tarde (de madrugada costuma ter vaga)."
fi

passo "Liberando a porta $PORTA_BEDROCK/UDP na Security List"
SUB_INST="$(o compute instance list-vnics --instance-id "$INST" --query 'data[0]."subnet-id"' --raw-output)"
for SL in $(o network subnet get --subnet-id "$SUB_INST" --query 'data."security-list-ids"' | jq -r '.[]'); do
  REGRAS="$(o network security-list get --security-list-id "$SL" --query 'data."ingress-security-rules"')"
  if echo "$REGRAS" | jq -e ".[] | select(.protocol==\"17\" and .\"udp-options\".\"destination-port-range\".min==$PORTA_BEDROCK)" >/dev/null; then
    echo "    já estava liberada"
  else
    NOVAS="$(echo "$REGRAS" | jq -c "[.[] | {protocol, source, sourceType: .\"source-type\", isStateless: .\"is-stateless\", description,
      tcpOptions: (if .\"tcp-options\" then ({destinationPortRange: .\"tcp-options\".\"destination-port-range\", sourcePortRange: .\"tcp-options\".\"source-port-range\"} | with_entries(select(.value != null))) else null end),
      udpOptions: (if .\"udp-options\" then ({destinationPortRange: .\"udp-options\".\"destination-port-range\", sourcePortRange: .\"udp-options\".\"source-port-range\"} | with_entries(select(.value != null))) else null end),
      icmpOptions: .\"icmp-options\"} | with_entries(select(.value != null))]
      + [{protocol:\"17\", source:\"0.0.0.0/0\", sourceType:\"CIDR_BLOCK\", isStateless:false, description:\"Minecraft Bedrock\",
          udpOptions:{destinationPortRange:{min:$PORTA_BEDROCK,max:$PORTA_BEDROCK}}}]")"
    o network security-list update --security-list-id "$SL" --ingress-security-rules "$NOVAS" --force >/dev/null
    echo "    liberada"
  fi
  break   # basta na primeira security list da sub-rede
done

IP="$(o compute instance list-vnics --instance-id "$INST" --query 'data[0]."public-ip"' --raw-output)"
[[ -n "$IP" && "$IP" != "null" ]] || falha "A máquina não tem IP público."
echo "    IP público: $IP"

passo "Esperando a máquina aceitar conexão SSH (1 a 3 minutos)"
SSH=(ssh -i "$CHAVE" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "ubuntu@$IP")
for i in $(seq 1 40); do
  if "${SSH[@]}" true 2>/dev/null; then break; fi
  sleep 8
  [[ $i -eq 40 ]] && falha "Não consegui entrar na máquina por SSH. Se ela foi criada pelo painel com outra chave, use a mesma chave aqui."
done

HEAP_GB=$(( MEMORIA_GB * 2 / 3 ))   # 2/3 da RAM para o Minecraft, o resto para o Ubuntu
passo "Instalando o servidor na máquina (leva uns 5 minutos)"
"${SSH[@]}" -t "sudo apt-get update -y >/dev/null && sudo apt-get install -y git >/dev/null && \
  rm -rf ServidorETEJBL && git clone -q -b $BRANCH $REPO && cd ServidorETEJBL && \
  sudo MEMORIA=${HEAP_GB}G bash scripts/instalar-servidor.sh"

cat <<EOF

=====================================================================
 Servidor pronto!
 No Minecraft Bedrock: Jogar > Servidores > Adicionar servidor
   Endereço: $IP
   Porta:    $PORTA_BEDROCK

 Para administrar, cole aqui no Cloud Shell:
   ssh -i ~/.ssh/minecraft ubuntu@$IP
 e depois use, por exemplo:
   mc cmd "fwhitelist add GamertagDoAmigo"
=====================================================================
EOF
