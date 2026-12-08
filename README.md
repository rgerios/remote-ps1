<div align="center">

# Venosan Remote Runner

**Execução remota de PowerShell e Shell em escala — com interface web, logs ao vivo, gráficos e sandbox de análise de código.**

![versão](https://img.shields.io/badge/versão-2.1.0-E30613?style=flat-square)
![python](https://img.shields.io/badge/Python-3.12-1C2B4A?style=flat-square&logo=python&logoColor=white)
![fastapi](https://img.shields.io/badge/FastAPI-0.115-1C2B4A?style=flat-square&logo=fastapi&logoColor=white)
![docker](https://img.shields.io/badge/Docker-pronto-1C2B4A?style=flat-square&logo=docker&logoColor=white)
![powershell](https://img.shields.io/badge/PowerShell-WinRM%20%7C%20SSH-1C2B4A?style=flat-square&logo=powershell&logoColor=white)
![bash](https://img.shields.io/badge/Shell-SSH-1C2B4A?style=flat-square&logo=gnubash&logoColor=white)

[Início rápido](#-início-rápido) ·
[Funcionalidades](#-funcionalidades) ·
[Sandbox](#-sandbox-de-análise) ·
[Scripts prontos](#-biblioteca-de-scripts) ·
[Segurança](#-segurança) ·
[API](#-api)

<br>

<img src="docs/04-execucao-ao-vivo.png" alt="Execução ao vivo" width="92%">

</div>

---

## ✨ Funcionalidades

| | |
|---|---|
| 🖥️ **Multi-transporte** | **WinRM** (NTLM, Kerberos, CredSSP, Basic · HTTP/HTTPS) para Windows, **SSH** (senha, chave, sudo) para Linux e PowerShell Core, e **Local** no próprio servidor. |
| 🎯 **Alvos em massa** | IP, hostname, `host:porta`, **faixa** (`10.10.1.10-80` ou `10.10.1.10-10.10.1.80`) e **CIDR** (`/16` a `/32`), com contagem e pré-visualização dos alvos. |
| 🔐 **Credenciais de execução** | Domínio, usuário e senha (montando `DOMINIO\usuario` automaticamente), chave SSH e senha de sudo. **Nunca são gravadas** — ficam só na memória do job. |
| 🧪 **Sandbox** | Parser oficial do PowerShell, PSScriptAnalyzer, `bash -n`, ShellCheck e verificação de **indentação** com correção automática. A execução passa pela sandbox antes de ser enviada. |
| 📡 **Logs ao vivo** | Terminal em tempo real via WebSocket, filtro por host, busca, "só erros", auto-scroll e cópia. |
| 📊 **Gráficos** | Status dos hosts, duração por host, linha do tempo e painel com taxa de sucesso dos últimos 14 dias. |
| 📚 **Biblioteca** | 27 scripts prontos organizados por categoria — 14 deles para rotina de **desktops Windows** — e scripts próprios salvos pela interface. |
| 🧾 **Histórico e exportação** | Toda execução fica registrada (SQLite) com exportação CSV/JSON e "Reexecutar". |
| 🐳 **Deploy em um comando** | Container endurecido (read-only, sem capabilities, usuário não-root) e HTTPS automático com Caddy. |

<table>
<tr>
<td width="50%"><img src="docs/02-painel.png" alt="Painel"><p align="center"><sub>Painel</sub></p></td>
<td width="50%"><img src="docs/03-nova-execucao-sandbox.png" alt="Nova execução"><p align="center"><sub>Nova execução: faixa de IP, credenciais e sandbox</sub></p></td>
</tr>
<tr>
<td><img src="docs/05-biblioteca.png" alt="Biblioteca"><p align="center"><sub>Biblioteca de scripts</sub></p></td>
<td><img src="docs/06-conectividade.png" alt="Conectividade"><p align="center"><sub>Teste de conectividade</sub></p></td>
</tr>
</table>

---

## 🚀 Início rápido

**Pré-requisitos:** um servidor Linux com acesso root (ou `sudo`) e saída para a internet. **Não é preciso instalar nada antes** — nem Docker.

```bash
git clone https://github.com/rgerios/remote-ps1.git
cd remote-ps1
./deploy.sh
```

No primeiro deploy, o script:

1. **identifica a distribuição** e instala o que faltar: `curl`, `git`, `openssl`, certificados, **Docker Engine**, **Docker Compose v2** e **Buildx** (repositório oficial da Docker);
2. habilita e inicia o serviço Docker, adiciona o usuário ao grupo `docker` e, se houver `firewalld` ou `ufw` ativo, libera a porta do serviço;
3. cria o `.env` (permissão `600`) com **usuário `admin`, senha aleatória de 20 caracteres** e chave de sessão de 64 caracteres;
4. constrói a imagem (Python 3.12 + PowerShell 7.4 + PSScriptAnalyzer + ShellCheck) e sobe o container;
5. aguarda o healthcheck e mostra **URL, usuário e senha**.

```text
  Acesso
    URL ......: http://10.0.0.15:8080
    Usuário ..: admin
    Senha ....: YkQ70gqM2txwc3tIAABt
```

#### Sistemas suportados

| Família | Distribuições | Origem do Docker |
|---|---|---|
| Debian | Ubuntu, Debian, Linux Mint, Pop!_OS, Raspberry Pi OS | repositório oficial `download.docker.com` |
| Red Hat | RHEL, Rocky, AlmaLinux, CentOS Stream, Oracle Linux, Fedora | repositório oficial `download.docker.com` |
| Amazon | Amazon Linux 2 / 2023 | pacote da distro + Compose/Buildx do GitHub |
| Outros | openSUSE/SLES, Arch, Alpine | pacotes da distro |
| Demais | — | instalador oficial `get.docker.com` |

Se o Docker já estiver instalado, ele é mantido; só o que faltar (Compose, Buildx) é adicionado. Em RHEL e derivados, a instalação substitui `podman-docker`/`runc` da distribuição pelos pacotes oficiais. Com SELinux em modo *Enforcing*, os volumes já são montados com rótulo `:z`.

| Variável | Efeito |
|---|---|
| `DRY_RUN=1 ./deploy.sh` | Mostra os comandos de instalação sem executar |
| `SKIP_DEPS=1` | Não instala dependências (servidor já preparado) |
| `SKIP_FIREWALL=1` | Não mexe no `firewalld`/`ufw` |

### Com HTTPS (recomendado fora da rede interna)

Aponte o DNS do domínio para o servidor, libere as portas 80/443 e rode:

```bash
./deploy.sh --https runner.venosan.com.br
```

O Caddy obtém o certificado Let's Encrypt, o cookie de sessão passa a ser `Secure`, e a porta 8080 fica restrita a `127.0.0.1`.

### Comandos do `deploy.sh`

| Comando | O que faz |
|---|---|
| `./deploy.sh` | Instala dependências, constrói e sobe tudo |
| `./deploy.sh install-deps` | Só prepara o servidor (Docker, Compose, utilitários) |
| `./deploy.sh --https DOMINIO` | Sobe com proxy HTTPS (Caddy) |
| `./deploy.sh credentials` | Mostra URL, usuário e senha |
| `./deploy.sh reset-password` | Gera nova senha de admin e reinicia |
| `./deploy.sh status` / `logs` | Estado dos containers / logs em tempo real |
| `./deploy.sh restart` / `stop` | Reinicia / para (os dados são preservados) |
| `./deploy.sh update` | `git pull` + rebuild + restart |
| `./deploy.sh backup` | Gera `backup-runner-AAAAMMDD-HHMM.tar.gz` do volume de dados |

> **Registry interno:** se o servidor não acessa o Docker Hub, defina `BASE_IMAGE` no `.env` apontando para um espelho de `python:3.12-slim-bookworm`.

### Desenvolvimento local (sem Docker)

```bash
./run_dev.sh          # Linux/macOS  →  http://localhost:8080
.\run_dev.ps1         # Windows
```

---

## 🔑 Login e operadores

| Variável | Uso |
|---|---|
| `RUNNER_ADMIN_USER` / `RUNNER_ADMIN_PASSWORD` | Conta principal (gerada pelo `deploy.sh`) |
| `RUNNER_USERS` | Operadores adicionais: `joao:SenhaForte1;maria:OutraSenha2` |
| `RUNNER_SECRET_KEY` | Assina as sessões; mantenha fixa para não derrubar logins |
| `RUNNER_SESSION_HOURS` | Duração da sessão (padrão 10 h) |

Depois de alterar o `.env`, aplique com `./deploy.sh restart`. Cada execução registra o operador que a disparou.

> As **credenciais de login da interface** são diferentes das **credenciais de execução** (conta de domínio/SSH usada nos alvos). Estas são digitadas a cada execução e não são persistidas.

---

## 🧪 Sandbox de análise

Todo script passa pela sandbox **antes** da execução. Nada é executado — o código só é lido por analisadores estáticos.

| Verificação | PowerShell | Shell |
|---|---|---|
| **Sintaxe** | `[System.Management.Automation.Language.Parser]::ParseInput` (o mesmo parser do `powershell.exe`) | `bash -n` |
| **Lint** | **PSScriptAnalyzer** (Error + Warning) | **ShellCheck** |
| **Indentação** | Por nível de bloco `{ }` `( )` `@( )` | Por `if/fi`, `for/do/done`, `case/esac`, `{ }`, here-docs |
| **Heurísticas** | `"$var:"` em string (resulta vazio), senha em texto puro, `Invoke-Expression`, tabs misturados com espaços, bloco não fechado | `rm -rf` com variável, senha em texto puro, quebras de linha CRLF, tabs misturados com espaços |

- Análise **automática enquanto se digita** (debounce de 0,9 s) ou sob demanda.
- Erros e avisos aparecem **marcados na margem do editor** com a linha destacada; clicar no item leva até a linha.
- **Corrigir indentação** reescreve os níveis usando a unidade detectada no próprio script (2 ou 4 espaços, ou tab). `Ctrl+Z` desfaz. O botão fica desabilitado enquanto houver erro de sintaxe.
- Se houver erros ao clicar em **Executar**, é pedida confirmação explícita.

---

## 📚 Biblioteca de scripts

### Desktops Windows — rotina de suporte

Todos são somente leitura. Saem com `0` (ok), `2` (requer atenção) ou `1` (falha), o que alimenta os gráficos de status.

| Script | Verifica |
|---|---|
| `desktop_health_overview` | Visão geral: SO, uptime, CPU, memória, disco, rede, Defender, reboot pendente |
| `disk_space_report` | Espaço por volume, com alerta abaixo de 15% / 10 GB |
| `pending_reboot_check` | Reboot pendente (CBS, Windows Update, renomeação, PendingFileRename) |
| `windows_update_status` | Últimas atualizações, serviço `wuauserv` e dias desde o último patch |
| `defender_status` | Proteção em tempo real, idade das assinaturas e ameaças recentes |
| `bitlocker_status` | Criptografia por volume e protetores de chave |
| `local_admins_audit` | Membros do grupo Administradores local |
| `installed_software` | Software instalado (32 e 64 bits) com versão e data |
| `startup_programs` | Itens de inicialização (Run, RunOnce, pastas Startup) |
| `event_log_errors` | Erros críticos do System/Application nas últimas 24 h |
| `network_diagnostics` | IP, gateway, DNS, resolução, ping e portas de serviços corporativos |
| `time_sync_check` | Sincronismo NTP (`w32tm`) e desvio de horário — essencial para Kerberos |
| `hardware_health` | Saúde dos discos (SMART/Storage), bateria, temperatura e memória |
| `printers_status` | Impressoras, fila, spooler e jobs travados |

### Windows · geral

`hardware_inventory` · `services_audit` · `test_connectivity` · `cleanup_temp_files` · `reboot_machine` · `install_lumu_desktop` · `demo_streaming`

### Servidores Linux

`linux_health_check` · `linux_inventory` · `pending_updates` · `docker_status` · `service_restart` · `demo_streaming`

### Adicionando scripts

Coloque o arquivo em `templates/powershell/<categoria>/` ou `templates/shell/<categoria>/` com um cabeçalho de comentário (`.SYNOPSIS` / `.DESCRIPTION` no PowerShell, `# Descrição:` no Shell). A pasta é montada somente leitura no container, então basta `./deploy.sh restart`. Scripts salvos pela interface ficam em **Meus scripts**.

---

## 🏗️ Arquitetura

```text
 Navegador ──HTTPS──▶ Caddy (opcional) ──▶ FastAPI / Uvicorn ──┬── WinRM (pywinrm) ──▶ Windows
   SPA + WebSocket                          JobManager         ├── SSH (asyncssh)  ──▶ Linux / pwsh
                                            Sandbox            └── Local (pwsh/bash)
                                            SQLite (WAL)  ◀── volume venosan-runner-data
```

```text
.
├── deploy.sh                 # deploy em um comando
├── docker-compose.yml        # runner + caddy (perfil https)
├── Dockerfile                # Python 3.12 + pwsh 7.4 + PSScriptAnalyzer + ShellCheck
├── .env.example
├── deploy/Caddyfile
├── backend/app/
│   ├── main.py               # rotas REST + WebSocket
│   ├── jobs.py               # orquestração, concorrência, timeout, cancelamento
│   ├── executors.py          # WinRM, SSH, local
│   ├── analyzer.py           # sandbox
│   ├── targets.py            # faixas, CIDR, host:porta
│   ├── auth.py · store.py · config.py
├── frontend/                 # SPA (HTML/CSS/JS, sem build)
├── templates/                # biblioteca de scripts
└── docs/                     # imagens do README
```

**Detalhes de execução**

- **WinRM:** o script é enviado por `-EncodedCommand` ou, se grande, em blocos para `%TEMP%`; a saída é lida por polling para streaming quase em tempo real. `param()` e `exit N` funcionam normalmente, e o CLIXML do stderr é limpo.
- **SSH:** Shell via `bash -s`; PowerShell via `pwsh -File` em arquivo temporário; sudo via `sudo -S`.
- **Concorrência** configurável (1–50) e **timeout por host**; o cancelamento interrompe os hosts pendentes e em execução.

---

## 🛡️ Segurança

**Já vem configurado**

- Container `read_only`, `no-new-privileges`, `cap_drop: ALL`, usuário não-root (uid 10001), `tmpfs` para `/tmp`, limites de CPU e memória.
- Sessão por cookie HMAC `HttpOnly` + `SameSite=Strict` (`Secure` com HTTPS); comparação de senha em tempo constante.
- Credenciais de execução **nunca** vão para disco, log ou banco — nem no navegador (o rascunho salvo omite segredos).
- `.env` gerado com permissão `600` e ignorado pelo Git.

**Checklist de produção**

- [ ] Publicar com `--https` ou manter acessível apenas por VPN/rede de gestão.
- [ ] Liberar no firewall só o necessário: servidor → alvos em 5985/5986 (WinRM) e 22 (SSH). O `deploy.sh` abre apenas a porta de entrada da interface.
- [ ] Usar uma conta de serviço dedicada para execução, com privilégio mínimo — de preferência via **LAPS**/tiering, nunca Domain Admin.
- [ ] Preferir **WinRM HTTPS (5986)** ou Kerberos; evitar Basic.
- [ ] Ativar `RUNNER_SSH_STRICT_HOST_KEYS=true` com `known_hosts` montado.
- [ ] Agendar `./deploy.sh backup`.

> **Kerberos:** construa com `WITH_KERBEROS=true` no `.env` e monte um `krb5.conf` em `/etc/krb5.conf`.

---

## 🔌 API

Todas as rotas exigem sessão (exceto `login` e `health`).

| Método | Rota | Descrição |
|---|---|---|
| `POST` | `/api/login` · `/api/logout` | Autenticação |
| `GET` | `/api/health` | Healthcheck (status e versão) |
| `GET` `POST` `DELETE` | `/api/scripts` | Biblioteca |
| `POST` | `/api/analyze` | Sandbox: `{script, language}` → issues, resumo, indentação corrigida |
| `POST` | `/api/targets/expand` · `/api/targets/probe` | Expandir alvos / testar portas TCP |
| `POST` `GET` | `/api/jobs` | Criar / listar execuções |
| `GET` `DELETE` | `/api/jobs/{id}` | Detalhe / remover |
| `POST` | `/api/jobs/{id}/cancel` | Cancelar |
| `GET` | `/api/jobs/{id}/export?format=csv\|json` | Exportar resultado |
| `GET` | `/api/stats` | Métricas do painel |
| `WS` | `/ws/jobs/{id}` | Stream: `snapshot` → `log` / `host` / `job` → `eof` |

```bash
curl -c c.txt -X POST http://localhost:8080/api/login \
     -H 'content-type: application/json' -d '{"username":"admin","password":"..."}'

curl -b c.txt -X POST http://localhost:8080/api/analyze \
     -H 'content-type: application/json' \
     -d '{"language":"powershell","script":"Get-Service | Where {$_.Status -eq \"Running\""}'
```

---

## 🩺 Solução de problemas

| Sintoma | Causa provável |
|---|---|
| `inacessível` | Porta fechada/firewall — use **Teste de conectividade** |
| WinRM `401` | Usuário sem `DOMINIO\`, conta sem permissão de WinRM, ou NTLM bloqueado por GPO |
| WinRM `Connection refused` | `Enable-PSRemoting -Force` não executado no alvo |
| Kerberos falha | Use o FQDN do host (não IP) e confira o horário (`time_sync_check`) |
| Sandbox sem PSScriptAnalyzer | Módulo não instalado no ambiente — o parser continua ativo |

---

<div align="center">
<sub>Venosan · Infraestrutura de TI · Remote Runner v2.1.0</sub>
</div>
