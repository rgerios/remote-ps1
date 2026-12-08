#!/usr/bin/env bash
# =============================================================================
#  Venosan Remote Runner — deploy em um comando
#
#  ./deploy.sh                          instala dependências e sobe em HTTPS (CA interna do servidor)
#  ./deploy.sh --domain FQDN [--email E] HTTPS com Let's Encrypt (DNS público + portas 80/443)
#  ./deploy.sh --cert CRT --key KEY     HTTPS com certificado próprio/corporativo
#  ./deploy.sh --hostnames "a,b"        nomes/IPs extras no certificado interno
#  ./deploy.sh ca                       exporta a CA interna para instalar nos desktops
#  ./deploy.sh install-deps|status|logs|stop|restart|update|credentials|reset-password|backup
#
#  Variáveis opcionais: SKIP_FIREWALL=1  SKIP_DEPS=1  DRY_RUN=1 (mostra sem executar)
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

RED=$'\e[38;5;160m'; GRN=$'\e[32m'; YEL=$'\e[33m'; DIM=$'\e[2m'; BLD=$'\e[1m'; RST=$'\e[0m'
info()  { echo "${DIM}›${RST} $*"; }
ok()    { echo "${GRN}✔${RST} $*"; }
warn()  { echo "${YEL}!${RST} $*"; }
die()   { echo "${RED}✖ $*${RST}" >&2; exit 1; }

banner() {
  echo
  echo "${RED}${BLD}  ██╗   ██╗███████╗███╗   ██╗ ██████╗ ███████╗ █████╗ ███╗   ██╗${RST}"
  echo "${RED}${BLD}  ██║   ██║██╔════╝████╗  ██║██╔═══██╗██╔════╝██╔══██╗████╗  ██║${RST}"
  echo "${RED}${BLD}  ╚██╗ ██╔╝█████╗  ██╔██╗ ██║██║   ██║███████╗███████║██╔██╗ ██║${RST}"
  echo "${RED}${BLD}   ╚████╔╝ ███████╗██║ ╚████║╚██████╔╝███████║██║  ██║██║ ╚████║${RST}"
  echo "${RED}${BLD}    ╚═══╝  ╚══════╝╚═╝  ╚═══╝ ╚═════╝ ╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝${RST}"
  echo "${DIM}                  Remote Runner · PowerShell & Shell${RST}"
  echo
}

# ============================================================== execução como root
SUDO=()
if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then SUDO=(sudo); fi
fi
DRY_RUN=${DRY_RUN:-0}

# root <comando...>  — executa com privilégio (ou só mostra, em DRY_RUN)
root() {
  if [ "$DRY_RUN" = 1 ]; then echo "  ${DIM}+ $*${RST}"; return 0; fi
  if [ "$(id -u)" -ne 0 ] && [ ${#SUDO[@]} -eq 0 ]; then
    die "É preciso root para instalar dependências. Rode como root ou instale o sudo."
  fi
  "${SUDO[@]}" "$@"
}
root_sh() { root sh -c "$1"; }   # para comandos com pipe/redirecionamento
has() { command -v "$1" >/dev/null 2>&1; }
# plugin_ok compose|buildx — o plugin do docker responde?
plugin_ok() {
  docker "$1" version >/dev/null 2>&1 && return 0
  [ "$DRY_RUN" != 1 ] && [ ${#SUDO[@]} -gt 0 ] && "${SUDO[@]}" docker "$1" version >/dev/null 2>&1
}

# ============================================================== detecção do sistema
OS_RELEASE_FILE=${OS_RELEASE_FILE:-/etc/os-release}
detect_os() {
  OS_KERNEL=$(uname -s)
  OS_ID=""; OS_LIKE=""; OS_CODENAME=""; OS_UBU_CODENAME=""; OS_NAME="$OS_KERNEL"
  if [ -r "$OS_RELEASE_FILE" ]; then
    { read -r OS_ID; read -r OS_LIKE; read -r OS_CODENAME; read -r OS_UBU_CODENAME; read -r OS_NAME; } < <(
      # shellcheck source=/dev/null
      . "$OS_RELEASE_FILE"
      printf '%s\n' "${ID:-}" "${ID_LIKE:-}" "${VERSION_CODENAME:-}" "${UBUNTU_CODENAME:-}" "${PRETTY_NAME:-${ID:-}}")
  fi
  case " $OS_ID $OS_LIKE " in
    *" ubuntu "*)                          OS_FAMILY=apt;    DOCKER_REPO=ubuntu; OS_CODENAME=${OS_UBU_CODENAME:-$OS_CODENAME} ;;
    *" debian "*|*" raspbian "*)           OS_FAMILY=apt;    DOCKER_REPO=debian ;;
    *" fedora "*)
      if [ "$OS_ID" = fedora ]; then       OS_FAMILY=dnf;    DOCKER_REPO=fedora
      elif [ "$OS_ID" = amzn ]; then       OS_FAMILY=amzn;   DOCKER_REPO=""
      elif [ "$OS_ID" = rhel ]; then       OS_FAMILY=dnf;    DOCKER_REPO=rhel
      else                                 OS_FAMILY=dnf;    DOCKER_REPO=centos; fi ;;   # rocky, alma, centos, oracle
    *" rhel "*|*" centos "*)               OS_FAMILY=dnf;    DOCKER_REPO=centos ;;
    *" amzn "*)                            OS_FAMILY=amzn;   DOCKER_REPO="" ;;
    *" suse "*|*" opensuse "*|*" sles "*)  OS_FAMILY=zypper; DOCKER_REPO="" ;;
    *" arch "*)                            OS_FAMILY=pacman; DOCKER_REPO="" ;;
    *" alpine "*)                          OS_FAMILY=apk;    DOCKER_REPO="" ;;
    *) if [ "$OS_KERNEL" = Darwin ]; then  OS_FAMILY=macos;  else OS_FAMILY=unknown; fi; DOCKER_REPO="" ;;
  esac
  [ "$OS_ID" = rhel ] && DOCKER_REPO=rhel
  return 0
}

# ============================================================== pacotes por família
pkg_base() {   # utilitários usados pelo deploy
  info "Instalando utilitários base (curl, git, openssl, certificados)…"
  case "$OS_FAMILY" in
    apt)    root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
            root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates curl gnupg git openssl ;;
    dnf)    root "$(dnf_cmd)" install -y -q ca-certificates curl git openssl tar ;;
    amzn)   root "$(dnf_cmd)" install -y -q ca-certificates git openssl tar || true ;;
    zypper) root zypper -n -q install ca-certificates curl git openssl tar ;;
    pacman) root pacman -Sy --noconfirm --needed ca-certificates curl git openssl ;;
    apk)    root apk add --no-cache ca-certificates curl git openssl bash ;;
    *)      has curl && has git && has openssl || warn "Instale manualmente: curl, git, openssl." ;;
  esac
}

dnf_cmd() { if has dnf; then echo dnf; else echo yum; fi; }

install_docker_engine() {
  info "Instalando Docker Engine para ${OS_NAME}…"
  case "$OS_FAMILY" in
    apt)
      [ -n "$OS_CODENAME" ] || die "Não identifiquei o codinome da distribuição (VERSION_CODENAME)."
      # pacotes não oficiais conflitam com o docker-ce
      for p in docker.io docker-doc docker-compose podman-docker containerd runc; do
        if dpkg -s "$p" >/dev/null 2>&1; then root env DEBIAN_FRONTEND=noninteractive apt-get remove -y -qq "$p"; fi
      done
      root install -m 0755 -d /etc/apt/keyrings
      root curl -fsSL "https://download.docker.com/linux/${DOCKER_REPO}/gpg" -o /etc/apt/keyrings/docker.asc
      root chmod a+r /etc/apt/keyrings/docker.asc
      root_sh "echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${DOCKER_REPO} ${OS_CODENAME} stable\" > /etc/apt/sources.list.d/docker.list"
      root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
      root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
      ;;
    dnf)
      local d; d=$(dnf_cmd)
      root curl -fsSL "https://download.docker.com/linux/${DOCKER_REPO}/docker-ce.repo" -o /etc/yum.repos.d/docker-ce.repo
      # --allowerasing troca podman-docker/runc da distro pelos pacotes oficiais
      root "$d" install -y -q --allowerasing docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
      ;;
    amzn)   root "$(dnf_cmd)" install -y -q docker ;;
    zypper) root zypper -n -q install docker ;;
    pacman) root pacman -Sy --noconfirm --needed docker docker-compose docker-buildx ;;
    apk)    root apk add --no-cache docker docker-cli-compose docker-cli-buildx ;;
    macos)  die "No macOS instale o Docker Desktop (brew install --cask docker), abra-o uma vez e rode o deploy novamente." ;;
    *)
      warn "Distribuição não reconhecida (${OS_NAME}); usando o instalador oficial get.docker.com."
      root_sh "curl -fsSL https://get.docker.com | sh"
      ;;
  esac
}

# Compose/Buildx direto do GitHub quando a distro não empacota (Amazon Linux, SUSE…)
install_cli_plugin() {   # install_cli_plugin compose|buildx
  local arch barch dir url ver
  case "$(uname -m)" in
    x86_64|amd64)  arch=x86_64; barch=amd64 ;;
    aarch64|arm64) arch=aarch64; barch=arm64 ;;
    armv7l)        arch=armv7;  barch=arm-v7 ;;
    *) die "Arquitetura $(uname -m) sem binário do docker $1." ;;
  esac
  dir=/usr/local/lib/docker/cli-plugins
  root mkdir -p "$dir"
  if [ "$1" = compose ]; then
    url="https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${arch}"
    root curl -fsSL "$url" -o "$dir/docker-compose"
    root chmod +x "$dir/docker-compose"
  else
    ver=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/docker/buildx/releases/latest 2>/dev/null | sed 's#.*/##') || ver=
    [ -n "$ver" ] && [ "${ver#v}" != "$ver" ] || ver=v0.19.3
    root curl -fsSL "https://github.com/docker/buildx/releases/download/${ver}/buildx-${ver}.linux-${barch}" -o "$dir/docker-buildx"
    root chmod +x "$dir/docker-buildx"
  fi
  ok "Plugin docker $1 instalado em $dir."
}

daemon_up() {
  docker info >/dev/null 2>&1 && return 0
  [ ${#SUDO[@]} -gt 0 ] && "${SUDO[@]}" docker info >/dev/null 2>&1
}

start_docker() {
  if [ "$DRY_RUN" != 1 ] && daemon_up; then return 0; fi
  info "Iniciando o serviço Docker…"
  if has systemctl && [ -d /run/systemd/system ]; then
    root systemctl enable --now docker >/dev/null 2>&1 || root systemctl enable --now docker
  elif has rc-update; then
    root rc-update add docker default >/dev/null 2>&1 || true; root service docker start || true
  elif has service; then
    root service docker start || true
  fi
  [ "$DRY_RUN" = 1 ] && return 0
  for _ in $(seq 1 15); do daemon_up && return 0; sleep 2; done
  die "O serviço Docker não iniciou. Verifique: systemctl status docker / journalctl -u docker"
}

open_firewall() {
  [ "${SKIP_FIREWALL:-0}" = 1 ] && return 0
  local ports=("$@") p
  if has firewall-cmd && root firewall-cmd --state >/dev/null 2>&1; then
    for p in "${ports[@]}"; do root firewall-cmd -q --permanent --add-port="$p/tcp"; done
    root firewall-cmd -q --reload; ok "firewalld: liberadas as portas ${ports[*]}/tcp."
  elif has ufw && root ufw status 2>/dev/null | grep -q "Status: active"; then
    for p in "${ports[@]}"; do root ufw allow "$p/tcp" >/dev/null; done
    ok "ufw: liberadas as portas ${ports[*]}/tcp."
  fi
}

# Garante tudo que o deploy precisa no servidor
ensure_deps() {
  [ "${SKIP_DEPS:-0}" = 1 ] && return 0
  detect_os
  info "Sistema: ${OS_NAME} ($(uname -m)) · família: ${OS_FAMILY}"

  local missing=0
  for c in curl git openssl; do has "$c" || missing=1; done
  if [ $missing = 1 ]; then pkg_base; fi

  if ! has docker; then
    install_docker_engine
    [ "$DRY_RUN" = 1 ] || has docker || die "A instalação do Docker não deixou o comando 'docker' disponível."
    ok "Docker Engine instalado."
  else
    ok "Docker já instalado ($(docker --version 2>/dev/null | sed 's/^Docker version //'))."
  fi
  start_docker

  # Compose v2 e Buildx (necessário para o build da imagem)
  if ! plugin_ok compose; then
    case "$OS_FAMILY" in
      apt) root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-compose-plugin >/dev/null 2>&1 \
             || root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-compose-v2 >/dev/null 2>&1 \
             || install_cli_plugin compose ;;
      dnf) root "$(dnf_cmd)" install -y -q docker-compose-plugin >/dev/null 2>&1 || install_cli_plugin compose ;;
      *)   install_cli_plugin compose ;;
    esac
  fi
  if ! plugin_ok buildx; then
    case "$OS_FAMILY" in
      apt) root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-buildx-plugin >/dev/null 2>&1 || install_cli_plugin buildx ;;
      dnf) root "$(dnf_cmd)" install -y -q docker-buildx-plugin >/dev/null 2>&1 || install_cli_plugin buildx ;;
      *)   install_cli_plugin buildx ;;
    esac
  fi

  # Usuário comum passa a usar docker sem sudo (vale a partir do próximo login)
  if [ "$(id -u)" -ne 0 ] && ! id -nG | grep -qw docker; then
    root usermod -aG docker "$(id -un)" 2>/dev/null && \
      warn "Usuário $(id -un) adicionado ao grupo 'docker' (efetivo no próximo login; nesta execução uso sudo)."
  fi

  if has getenforce && [ "$(getenforce 2>/dev/null)" = Enforcing ]; then
    info "SELinux em modo Enforcing: volumes já montados com rótulo ':z'."
  fi
  return 0
}

# ============================================================== docker/compose
need_docker() {
  ensure_deps
  [ "$DRY_RUN" = 1 ] && { DOCKER=(echo docker); COMPOSE=(echo docker compose); return 0; }
  if docker info >/dev/null 2>&1; then DOCKER=(docker)
  elif [ ${#SUDO[@]} -gt 0 ] && "${SUDO[@]}" docker info >/dev/null 2>&1; then DOCKER=("${SUDO[@]}" docker)
  else die "O daemon do Docker não respondeu. Verifique: systemctl status docker"; fi
  if "${DOCKER[@]}" compose version >/dev/null 2>&1; then COMPOSE=("${DOCKER[@]}" compose)
  elif has docker-compose; then COMPOSE=(docker-compose); [ "${DOCKER[0]}" = docker ] || COMPOSE=("${SUDO[@]}" docker-compose)
  else die "Docker Compose v2 não encontrado mesmo após a instalação."; fi
  ok "Docker $("${DOCKER[@]}" version -f '{{.Server.Version}}' 2>/dev/null) · Compose $("${COMPOSE[@]}" version --short 2>/dev/null)"
}

rand() { # rand <tamanho>
  if has openssl; then openssl rand -base64 64 | tr -dc 'A-Za-z0-9' | head -c "$1"
  else LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; fi
}

env_get() { grep -E "^$1=" .env 2>/dev/null | tail -1 | cut -d= -f2- || true; }
env_set() {
  local k=$1 v=$2
  if grep -qE "^$k=" .env; then
    local tmp; tmp=$(mktemp); awk -v k="$k" -v v="$v" -F= 'BEGIN{OFS="="} $1==k{print k"="v; next} {print}' .env >"$tmp" && cat "$tmp" >.env && rm -f "$tmp"
  else echo "$k=$v" >>.env; fi
}

ensure_env() {
  if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"
    env_set RUNNER_SECRET_KEY "$(rand 64)"
    NEW_CREDS=1
    ok "Arquivo .env criado com credenciais novas (permissão 600)."
  fi
  if [ "$(env_get RUNNER_ADMIN_PASSWORD)" = "__GERAR__" ]; then env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"; NEW_CREDS=1; fi
  if [ "$(env_get RUNNER_SECRET_KEY)" = "__GERAR__" ]; then env_set RUNNER_SECRET_KEY "$(rand 64)"; fi
  # .env de versões anteriores: acrescenta as chaves de HTTPS
  env_default RUNNER_TLS_MODE internal
  env_default RUNNER_DOMAIN ""
  env_default RUNNER_ACME_EMAIL ""
  env_default RUNNER_HOSTNAMES ""
  env_default RUNNER_HTTP_PORT 80
  env_default RUNNER_HTTPS_PORT 443
  env_set RUNNER_COOKIE_SECURE true
  chmod 600 .env
  return 0
}
env_default() { grep -qE "^$1=" .env || echo "$1=$2" >>.env; }

compose() { "${COMPOSE[@]}" "$@"; }

# ============================================================== HTTPS
is_ip() { [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

# IPs e nomes do servidor (ignora interfaces do Docker)
detect_names() {
  local names=() n
  if has ip; then
    while read -r n; do names+=("$n"); done < <(ip -4 -o addr show scope global 2>/dev/null \
      | awk '$2 !~ /^(docker|br-|veth|virbr|cni|flannel|cali|tun)/ {split($4,a,"/"); print a[1]}')
  else
    for n in $(hostname -I 2>/dev/null); do is_ip "$n" && [[ $n != 172.17.* ]] && names+=("$n"); done
  fi
  n=$(hostname -f 2>/dev/null || true); [ -n "$n" ] && names+=("$n")
  n=$(hostname -s 2>/dev/null || hostname 2>/dev/null || true); [ -n "$n" ] && names+=("$n")
  names+=(localhost 127.0.0.1)
  printf '%s\n' "${names[@]}"
}

# Lista final de nomes do certificado, sem repetição, preservando a ordem
tls_names() {
  local extra mode dom
  mode=$(env_get RUNNER_TLS_MODE); dom=$(env_get RUNNER_DOMAIN)
  extra=$(env_get RUNNER_HOSTNAMES | tr ',; ' '\n\n\n')
  case "$mode" in
    acme)   printf '%s\n' "$dom" ;;
    custom) # nomes do próprio certificado (SAN); sem SAN, cai no domínio/nomes detectados
            if [ -s deploy/certs/cert.pem ] && has openssl; then
              openssl x509 -in deploy/certs/cert.pem -noout -ext subjectAltName 2>/dev/null \
                | tr ',' '\n' | sed -n 's/^ *\(DNS\|IP Address\)://p' | awk 'NF && !seen[$0]++'
            fi | grep . || { [ -n "$dom" ] && echo "$dom"; echo "$extra"; detect_names; } | awk 'NF && !seen[$0]++' ;;
    *)      { [ -n "$dom" ] && echo "$dom"; echo "$extra"; detect_names; } | awk 'NF && !seen[$0]++' ;;
  esac
}

write_caddyfile() {
  local mode dom email hport names=() n sites="" tls_line="" hsts primary redir
  mode=$(env_get RUNNER_TLS_MODE); dom=$(env_get RUNNER_DOMAIN); email=$(env_get RUNNER_ACME_EMAIL)
  hport=$(env_get RUNNER_HTTPS_PORT); hport=${hport:-443}
  while read -r n; do names+=("$n"); done < <(tls_names)
  [ ${#names[@]} -gt 0 ] || die "Nenhum nome/IP para o certificado. Informe --hostnames ou --domain."
  # clientes que acessam por IP não enviam SNI: o padrão é o primeiro IP do servidor
  primary=${names[0]}
  for n in "${names[@]}"; do
    if is_ip "$n" && [ "$n" != 127.0.0.1 ]; then primary=$n; break; fi
  done
  for n in "${names[@]}"; do sites+="https://$n, "; done
  sites=${sites%, }
  case "$mode" in
    acme)     [ -n "$dom" ] || die "Modo acme exige --domain."
              tls_line=${email:+"tls $email"}
              hsts='Strict-Transport-Security "max-age=31536000"' ;;
    custom)   [ -s deploy/certs/cert.pem ] && [ -s deploy/certs/key.pem ] || [ "$DRY_RUN" = 1 ] \
                || die "Certificado não encontrado em deploy/certs/ — use ./deploy.sh --cert ARQ --key ARQ"
              tls_line="tls /certs/cert.pem /certs/key.pem"
              hsts='Strict-Transport-Security "max-age=31536000"' ;;
    internal) tls_line="tls internal"
              hsts='' ;;   # sem HSTS até a CA estar distribuída (permite o aviso no 1º acesso)
    *)        die "RUNNER_TLS_MODE inválido: $mode (use internal, acme ou custom)" ;;
  esac
  if [ "$hport" = 443 ]; then redir='https://{host}{uri}'; else redir="https://{host}:$hport{uri}"; fi

  mkdir -p deploy/certs
  # remove linhas só com espaços e compacta linhas em branco repetidas
  sed '/^[[:space:]]\+$/d' <<CADDY | cat -s > deploy/Caddyfile
# Gerado pelo deploy.sh em $(date '+%Y-%m-%d %H:%M') — não edite; altere o .env e rode ./deploy.sh
{
	admin off
	auto_https disable_redirects
	default_sni $primary
	servers {
		protocols h1 h2
	}
$( [ "$mode" = internal ] && printf '\tskip_install_trust\n\tpki {\n\t\tca local {\n\t\t\tname "Venosan Remote Runner CA"\n\t\t}\n\t}\n' )
$( [ "$mode" = acme ] && [ -n "$email" ] && printf '\temail %s\n' "$email" )
}

(runner) {
	encode zstd gzip
	header {
		-Server
		${hsts}
	}
	reverse_proxy runner:8080
	log {
		output stdout
		format console
	}
}

# HTTP só redireciona para HTTPS
http:// {
	redir $redir permanent
}

$sites {
	${tls_line}
	import runner
}
CADDY
  ok "Caddyfile gerado — modo TLS: ${BLD}$mode${RST} · nomes: ${names[*]}"
}

install_custom_cert() {   # install_custom_cert CRT KEY
  local crt=$1 key=$2
  [ -r "$crt" ] || die "Certificado não encontrado: $crt"
  [ -r "$key" ] || die "Chave não encontrada: $key"
  if has openssl && [ "$DRY_RUN" != 1 ]; then
    openssl x509 -in "$crt" -noout >/dev/null 2>&1 || die "$crt não é um certificado PEM válido."
    local a b
    a=$(openssl x509 -in "$crt" -noout -pubkey | openssl sha256)
    b=$(openssl pkey -in "$key" -pubout 2>/dev/null | openssl sha256)
    [ "$a" = "$b" ] || die "A chave privada não corresponde ao certificado."
    openssl x509 -in "$crt" -noout -checkend 0 >/dev/null || die "O certificado está vencido."
    info "Certificado: $(openssl x509 -in "$crt" -noout -subject | sed 's/^subject=//') · vence em $(openssl x509 -in "$crt" -noout -enddate | cut -d= -f2)"
  fi
  # o Caddy roda como root sem CAP_DAC_OVERRIDE: arquivos precisam ser do root
  root install -d -m 0755 deploy/certs
  root install -m 0644 -o 0 -g 0 "$crt" deploy/certs/cert.pem
  root install -m 0600 -o 0 -g 0 "$key" deploy/certs/key.pem
  ok "Certificado próprio instalado em deploy/certs/."
}

export_ca() {
  local out=venosan-runner-ca.crt
  if [ "$(env_get RUNNER_TLS_MODE)" != internal ]; then
    warn "O modo TLS atual é '$(env_get RUNNER_TLS_MODE)': não há CA interna para exportar."; return 0
  fi
  [ "$DRY_RUN" = 1 ] && { echo "  + docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt $out"; return 0; }
  for _ in $(seq 1 15); do
    compose cp caddy:/data/caddy/pki/authorities/local/root.crt "$out" >/dev/null 2>&1 && break
    sleep 2
  done
  [ -s "$out" ] || { warn "A CA ainda não foi gerada (o proxy está no ar?). Rode ./deploy.sh ca em instantes."; return 0; }
  chmod 644 "$out"
  echo
  echo "  ${BLD}CA interna exportada:${RST} $(pwd)/$out"
  has openssl && echo "  SHA-256: $(openssl x509 -in "$out" -noout -fingerprint -sha256 | cut -d= -f2)"
  cat <<TXT

  Para os navegadores confiarem no certificado, instale essa CA como raiz confiável:
    • Domínio (GPO): Configuração do Computador › Políticas › Configurações do Windows ›
      Configurações de Segurança › Políticas de Chave Pública › Autoridades de Certificação Raiz Confiáveis › Importar
    • Máquina avulsa (PowerShell admin):  certutil -addstore -f Root venosan-runner-ca.crt
    • Linux: cp $out /usr/local/share/ca-certificates/ && update-ca-certificates
    • macOS: sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain $out

  Confira a impressão digital SHA-256 acima antes de distribuir.
TXT
}

wait_healthy() {
  [ "$DRY_RUN" = 1 ] && return 0
  info "Aguardando o serviço ficar saudável…"
  local st
  for _ in $(seq 1 60); do
    st=$("${DOCKER[@]}" inspect -f '{{.State.Health.Status}}' venosan-runner 2>/dev/null || echo starting)
    [ "$st" = "healthy" ] && { ok "Runner saudável."; return 0; }
    [ "$st" = "unhealthy" ] && break
    sleep 2
  done
  "${DOCKER[@]}" logs --tail 40 venosan-runner || true
  die "O container não ficou saudável. Veja os logs acima (./deploy.sh logs)."
}

wait_https() {
  [ "$DRY_RUN" = 1 ] && return 0
  local name port
  name=$(tls_names | head -1); port=$(env_get RUNNER_HTTPS_PORT); port=${port:-443}
  info "Verificando HTTPS em https://$name:$port …"
  for _ in $(seq 1 45); do
    if curl -fsk --max-time 5 --resolve "$name:$port:127.0.0.1" "https://$name:$port/api/health" >/dev/null 2>&1; then
      ok "HTTPS respondendo."
      return 0
    fi
    sleep 2
  done
  "${DOCKER[@]}" logs --tail 30 venosan-runner-proxy || true
  warn "O HTTPS ainda não respondeu. Em modo acme, confira o DNS e as portas 80/443 (./deploy.sh logs)."
}

show_access() {
  local mode port suffix n first=1
  mode=$(env_get RUNNER_TLS_MODE); port=$(env_get RUNNER_HTTPS_PORT); port=${port:-443}
  [ "$port" = 443 ] && suffix="" || suffix=":$port"
  echo
  echo "  ${BLD}Acesso (HTTPS · modo $mode)${RST}"
  while read -r n; do
    case "$n" in localhost|127.0.0.1) continue ;; esac
    if [ $first = 1 ]; then echo "    URL ......: ${BLD}https://$n$suffix${RST}"; first=0
    else echo "                https://$n$suffix"; fi
  done < <(tls_names)
  echo "    Usuário ..: ${BLD}$(env_get RUNNER_ADMIN_USER)${RST}"
  echo "    Senha ....: ${BLD}$(env_get RUNNER_ADMIN_PASSWORD)${RST}"
  echo
  echo "  ${DIM}Credenciais guardadas em $(pwd)/.env  ·  ./deploy.sh credentials para ver de novo${RST}"
  if [ "$mode" = internal ]; then
    warn "Certificado emitido pela CA interna do servidor: os navegadores avisarão até a CA ser instalada."
    echo "    ${DIM}Exporte e distribua com: ./deploy.sh ca   (ou use --domain / --cert para um certificado público/corporativo)${RST}"
  fi
  echo
}

# ============================================================== comandos
cmd_up() {
  local crt="" key=""
  banner
  while [ $# -gt 0 ]; do
    case "$1" in
      up) ;;
      --https|--domain) [ -n "${2:-}" ] || die "Informe o domínio: $1 runner.venosan.com.br"; DOM_ARG=$2; shift ;;
      --email)          EMAIL_ARG=${2:-}; shift ;;
      --cert)           crt=${2:-}; shift ;;
      --key)            key=${2:-}; shift ;;
      --hostnames)      HOSTS_ARG=${2:-}; shift ;;
      --self-signed|--internal) MODE_ARG=internal ;;
      *) die "Opção desconhecida: $1 (use --help)" ;;
    esac
    shift
  done
  [ -n "$crt" ] && [ -z "$key" ] && die "--cert exige --key."
  [ -n "$key" ] && [ -z "$crt" ] && die "--key exige --cert."

  need_docker; ensure_env
  [ -n "${HOSTS_ARG:-}" ] && env_set RUNNER_HOSTNAMES "$HOSTS_ARG"
  [ -n "${EMAIL_ARG:-}" ] && env_set RUNNER_ACME_EMAIL "$EMAIL_ARG"
  if [ -n "$crt" ]; then
    install_custom_cert "$crt" "$key"; env_set RUNNER_TLS_MODE custom
    [ -n "${DOM_ARG:-}" ] && env_set RUNNER_DOMAIN "$DOM_ARG"
  elif [ -n "${DOM_ARG:-}" ]; then
    env_set RUNNER_DOMAIN "$DOM_ARG"; env_set RUNNER_TLS_MODE acme
  elif [ -n "${MODE_ARG:-}" ]; then
    env_set RUNNER_TLS_MODE "$MODE_ARG"
  fi

  write_caddyfile
  open_firewall "$(env_get RUNNER_HTTP_PORT)" "$(env_get RUNNER_HTTPS_PORT)"
  info "Construindo a imagem (primeira vez leva alguns minutos)…"
  compose build --pull
  info "Subindo os containers…"
  compose up -d --remove-orphans
  wait_healthy
  wait_https
  if [ "${NEW_CREDS:-0}" = 1 ]; then ok "Credenciais de acesso geradas:"; fi
  show_access
  if [ "$(env_get RUNNER_TLS_MODE)" = internal ] && [ ! -s venosan-runner-ca.crt ]; then export_ca; fi
}

case "${1:-up}" in
  -h|--help|help)      sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  up|--*)              cmd_up "$@" ;;
  install-deps|deps)   banner; ensure_deps; ok "Dependências prontas." ;;
  ca)                  need_docker; ensure_env; export_ca ;;
  status)              need_docker; compose ps ;;
  logs)                need_docker; compose logs -f --tail 200 ;;
  stop|down)           need_docker; compose down; ok "Parado (dados e certificados preservados nos volumes)." ;;
  restart)             need_docker; compose restart; wait_healthy; wait_https ;;
  update)              need_docker; if [ -d .git ]; then git pull --ff-only; fi; shift; cmd_up "$@" ;;
  credentials|creds)   ensure_env; show_access ;;
  reset-password)      need_docker; ensure_env; env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"; compose up -d --force-recreate runner; wait_healthy; ok "Senha redefinida."; show_access ;;
  backup)              need_docker; f="backup-runner-$(date +%Y%m%d-%H%M).tar.gz"
                       "${DOCKER[@]}" run --rm -v venosan-runner-data:/data:ro -v venosan-runner-caddy-data:/caddy:ro -v "$(pwd)":/out alpine \
                         tar czf "/out/$f" -C / data caddy && chmod 600 "$f" && ok "Backup (dados + certificados/CA) salvo em $f" ;;
  *)                   die "Comando desconhecido: $1 (use --help)" ;;
esac
