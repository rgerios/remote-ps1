#!/usr/bin/env bash
# =============================================================================
#  Venosan Remote Runner — deploy em um comando
#
#  ./deploy.sh                     instala/atualiza e sobe em http://SERVIDOR:8080
#  ./deploy.sh --https DOMINIO     sobe atrás do Caddy com HTTPS automático
#  ./deploy.sh status|logs|stop|restart|update|credentials|reset-password|backup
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

# ---------------------------------------------------------------- pré-requisitos
need_docker() {
  command -v docker >/dev/null 2>&1 || die "Docker não encontrado. Instale: https://docs.docker.com/engine/install/"
  docker info >/dev/null 2>&1 || die "Sem acesso ao Docker (daemon parado ou usuário fora do grupo 'docker')."
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else die "Docker Compose v2 não encontrado (pacote docker-compose-plugin)."; fi
}

rand() { # rand <tamanho>
  if command -v openssl >/dev/null 2>&1; then openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "$1"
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
  [ "$(env_get RUNNER_ADMIN_PASSWORD)" = "__GERAR__" ] && { env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"; NEW_CREDS=1; }
  [ "$(env_get RUNNER_SECRET_KEY)" = "__GERAR__" ] && env_set RUNNER_SECRET_KEY "$(rand 64)"
  return 0
}

compose() {
  local profiles=()
  [ -n "$(env_get RUNNER_DOMAIN)" ] && profiles=(--profile https)
  "${COMPOSE[@]}" "${profiles[@]}" "$@"
}

wait_healthy() {
  info "Aguardando o serviço ficar saudável…"
  for _ in $(seq 1 60); do
    st=$(docker inspect -f '{{.State.Health.Status}}' venosan-runner 2>/dev/null || echo starting)
    [ "$st" = "healthy" ] && { ok "Runner saudável."; return 0; }
    [ "$st" = "unhealthy" ] && break
    sleep 2
  done
  docker logs --tail 40 venosan-runner || true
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

# ---------------------------------------------------------------- comandos
cmd_up() {
  banner; need_docker; ensure_env
  if [ "${1:-}" = "--https" ]; then
    [ -n "${2:-}" ] || die "Informe o domínio: ./deploy.sh --https runner.venosan.com.br"
    env_set RUNNER_DOMAIN "$2"; env_set RUNNER_COOKIE_SECURE true; env_set RUNNER_BIND 127.0.0.1
    ok "HTTPS habilitado para $2 (porta 8080 restrita a localhost)."
  fi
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
  status)              need_docker; compose ps ;;
  logs)                need_docker; compose logs -f --tail 200 ;;
  stop|down)           need_docker; compose down; ok "Parado (dados preservados no volume venosan-runner-data)." ;;
  restart)             need_docker; compose restart; wait_healthy ;;
  update)              need_docker; [ -d .git ] && git pull --ff-only; cmd_up ;;
  credentials|creds)   ensure_env; show_access ;;
  reset-password)      need_docker; ensure_env; env_set RUNNER_ADMIN_PASSWORD "$(rand 20)"; compose up -d --force-recreate runner; wait_healthy; ok "Senha redefinida."; show_access ;;
  backup)              need_docker; f="backup-runner-$(date +%Y%m%d-%H%M).tar.gz"
                       docker run --rm -v venosan-runner-data:/data:ro -v "$(pwd)":/out alpine tar czf "/out/$f" -C /data . && ok "Backup salvo em $f" ;;
  -h|--help|help)      sed -n '3,7p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)                   die "Comando desconhecido: $1 (use --help)" ;;
esac
