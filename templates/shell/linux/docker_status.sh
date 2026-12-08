#!/usr/bin/env bash
# SYNOPSIS: Status de containers Docker
# DESCRIPTION: Containers em execução, parados, unhealthy e uso de disco do Docker.
command -v docker >/dev/null || { echo "Docker não instalado" >&2; exit 1; }
echo "[VENOSAN TI] Docker em $(hostname) - $(docker --version)"
docker ps -a --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'
UNH=$(docker ps --filter health=unhealthy -q | wc -l)
EXT=$(docker ps -a --filter status=exited -q | wc -l)
echo; docker system df
echo "------------------------------------------------------"
echo "Unhealthy: $UNH | Parados: $EXT"
[ "$UNH" -gt 0 ] && exit 2 || exit 0
