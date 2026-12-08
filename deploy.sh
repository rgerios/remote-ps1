#!/usr/bin/env bash
# =============================================================================
#  Venosan Remote Runner — deploy em um comando
#
#  ./deploy.sh                     instala dependências (Docker etc.) e sobe em http://SERVIDOR:8080
#  ./deploy.sh --https DOMINIO     idem, atrás do Caddy com HTTPS automático
#  ./deploy.sh install-deps        só instala/valida as dependências do servidor
#  ./deploy.sh status|logs|stop|restart|update|credentials|reset-password|backup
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
  return 0
}

compose() {
  local profiles=()
  [ -n "$(env_get RUNNER_DOMAIN)" ] && profiles=(--profile https)
  "${COMPOSE[@]}" "${profiles[@]}" "$@"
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

show_access() {
  local dom port ip
  dom=$(env_get RUNNER_DOMAIN); port=$(env_get RUNNER_PORT); port=${port:-8080}
  ip=$(hostname -I 2>/dev/null | awk '{print $1}'); ip=${ip:-localhost}
  echo
  echo "  ${BLD}Acesso${RST}"
  if [ -n "$dom" ]; then echo "    URL ......: ${BLD}https://$dom${RST}"
  else echo "    URL ......: ${BLD}http://$ip:$port${RST}"; fi
  echo "    Usuário ..: ${BLD}$(env_get RUNNER_ADMIN_USER)${RST}"
  echo "    Senha ....: ${BLD}$(env_get RUNNER_ADMIN_PASSWORD)${RST}"
  echo
  echo "  ${DIM}Credenciais guardadas em $(pwd)/.env  ·  ./deploy.sh credentials para ver de novo${RST}"
  if [ -z "$dom" ]; then warn "Sem HTTPS: use apenas em rede interna/VPN ou rode ./deploy.sh --https SEU.DOMINIO"; fi
  echo
}

# ============================================================== comandos
cmd_up() {
  banner; need_docker; ensure_env
  if [ "${1:-}" = "--https" ]; then
    [ -n "${2:-}" ] || die "Informe o domínio: ./deploy.sh --https runner.venosan.com.br"
    env_set RUNNER_DOMAIN "$2"; env_set RUNNER_COOKIE_SECURE true; env_set RUNNER_BIND 127.0.0.1
    ok "HTTPS habilitado para $2 (porta 8080 restrita a localhost)."
  fi
  if [ -n "$(env_get RUNNER_DOMAIN)" ]; then open_firewall 80 443
  else local p; p=$(env_get RUNNER_PORT); open_firewall "${p:-8080}"; fi
  info "Construindo a imagem (primeira vez leva alguns minutos)…"
  compose build --pull
  info "Subindo os containers…"
  compose up -d --remove-orphans
  wait_healthy
  if [ "${NEW_CREDS:-0}" = 1 ]; then ok "Credenciais de acesso geradas:"; fi
  show_access
}

case "${1:-up}" in
  up|--https)          cmd_up "$@" ;;
  install-deps|deps)   banner; ensure_deps; ok "Dependências prontas." ;;
  status)              need_docker; compose ps ;;
  logs)                need_docker; compose logs -f --tail 200 ;;
  stop|down)           need_docker; compose down; ok "Parado (dados preservados no volume venosan-runner-data)." ;;
  restart)             need_docker; compose restart; wait_healthy ;;
  update)              need_docker; if [ -d .git ]; then git pull --ff-only; fi; cmd_up ;;
  credentials|creds)   ensure_env; show_access ;;
  reset-password)      need_docker; ensure_env; env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"; compose up -d --force-recreate runner; wait_healthy; ok "Senha redefinida."; show_access ;;
  backup)              need_docker; f="backup-runner-$(date +%Y%m%d-%H%M).tar.gz"
                       "${DOCKER[@]}" run --rm -v venosan-runner-data:/data:ro -v "$(pwd)":/out alpine tar czf "/out/$f" -C /data . && ok "Backup salvo em $f" ;;
  -h|--help|help)      sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)                   die "Comando desconhecido: $1 (use --help)" ;;
esac
