# ServidorETEJBL

Servidor de Minecraft grátis e 24/7 na Oracle Cloud (Always Free), feito para jogar com os amigos só no **Bedrock** (celular, Windows, Xbox, PlayStation, Switch). Ninguém precisa ter o Minecraft Java.

O servidor oficial do Bedrock só existe para processadores Intel/AMD, e a máquina grátis forte da Oracle é ARM. Por isso o servidor roda Paper (Java) com os plugins [Geyser](https://geysermc.org/) e [Floodgate](https://hangar.papermc.io/GeyserMC/Floodgate), que traduzem a conexão do Bedrock. O Paper só roda por dentro; a porta do Java fica fechada.

## O que tem aqui

| Arquivo | Para que serve |
| --- | --- |
| `scripts/instalar-servidor.sh` | Instala Java 25, baixa o Paper estável mais novo, o Geyser e o Floodgate, cria o serviço `minecraft` (liga no boot e reinicia se cair), abre a porta 19132/UDP no iptables e agenda backup e atualização do Geyser |
| `scripts/mc` | Atalhos: `mc console`, `mc cmd "whitelist add Fulano"`, `mc status`, `mc logs`, `mc restart`, `mc backup`, `mc atualizar` |
| `scripts/atualizar-plugins.sh` | Baixa o Geyser e o Floodgate mais novos (instalado como `mc-atualizar-plugins`, roda toda segunda às 05:30) |
| `scripts/backup.sh` | Backup do mundo (instalado como `mc-backup`), roda todo dia às 05:00 e guarda os 7 últimos |

## Como usar

Pré-requisito: uma VM Ubuntu 24.04 na Oracle Cloud (Ampere A1, 2 OCPUs e 12 GB no plano grátis) com a porta 19132 UDP liberada na Security List.

Dentro da VM:

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/fabioholimadev/ServidorETEJBL.git
cd ServidorETEJBL
sudo bash scripts/instalar-servidor.sh
```

Opções (antes do `sudo bash ...`, use `sudo MEMORIA=6G bash scripts/instalar-servidor.sh`):

- `MEMORIA` RAM do Minecraft, padrão `8G`
- `VERSAO` versão do Minecraft, padrão a mais nova com build estável do Paper
- `PORTA` porta interna do Paper, padrão `25565`
- `ABRIR_JAVA=sim` também deixa jogadores Java entrarem (abre a porta TCP)
- `PORTA_BEDROCK` porta Bedrock, padrão `19132`
- `ACEITO_EULA=sim` aceita a [EULA do Minecraft](https://aka.ms/MinecraftEULA) sem perguntar

O servidor começa com whitelist ligada. Libere cada amigo pelo gamertag do Xbox com `mc cmd "fwhitelist add Gamertag"`. No Bedrock, adicione o servidor com o IP da VM e a porta 19132.

Onde fica cada coisa na VM: servidor em `/opt/minecraft/servidor`, backups em `/opt/minecraft/backups`, log do backup em `/var/log/mc-backup.log`.
