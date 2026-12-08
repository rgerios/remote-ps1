#!/usr/bin/env bash
# SYNOPSIS: Reinício controlado de serviço systemd
# DESCRIPTION: Reinicia o serviço definido em SERVICE e valida se voltou ativo. Marque "usar sudo" na execução.
SERVICE="${SERVICE:-nginx}"
echo "[VENOSAN TI] Reiniciando $SERVICE em $(hostname)"
systemctl is-enabled "$SERVICE" >/dev/null 2>&1 || { echo "Serviço $SERVICE não encontrado" >&2; exit 1; }
systemctl restart "$SERVICE" || exit 1
sleep 2
if systemctl is-active --quiet "$SERVICE"; then
  echo "[OK] $SERVICE ativo"; systemctl status "$SERVICE" --no-pager -n 5
else
  echo "[FALHA] $SERVICE não subiu" >&2; journalctl -u "$SERVICE" -n 20 --no-pager >&2; exit 2
fi
