# ServidorETEJBL

Servidor de Minecraft Java (Paper) grátis e 24/7 na Oracle Cloud (Always Free), feito para jogar com os amigos.

## O que tem aqui

| Arquivo | Para que serve |
| --- | --- |
| `scripts/instalar-servidor.sh` | Instala Java 25, baixa o Paper estável mais novo, cria o serviço `minecraft` (liga no boot e reinicia se cair), abre a porta 25565 no iptables e agenda o backup diário |
| `scripts/mc` | Atalhos: `mc console`, `mc cmd "whitelist add Fulano"`, `mc status`, `mc logs`, `mc restart`, `mc backup` |
| `scripts/backup.sh` | Backup do mundo (instalado como `mc-backup`), roda todo dia às 05:00 e guarda os 7 últimos |

## Como usar

Pré-requisito: uma VM Ubuntu 24.04 na Oracle Cloud (Ampere A1, 2 OCPUs e 12 GB no plano grátis) com a porta 25565 TCP liberada na Security List.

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
- `PORTA` padrão `25565`
- `ACEITO_EULA=sim` aceita a [EULA do Minecraft](https://aka.ms/MinecraftEULA) sem perguntar

O servidor começa com whitelist ligada. Libere cada amigo com `mc cmd "whitelist add NomeDoAmigo"`.

Onde fica cada coisa na VM: servidor em `/opt/minecraft/servidor`, backups em `/opt/minecraft/backups`, log do backup em `/var/log/mc-backup.log`.
