#!/usr/bin/env bash
# SYNOPSIS: Verificação de atualizações pendentes
# DESCRIPTION: Lista atualizações de segurança/pacotes pendentes (apt, dnf ou yum) sem instalar nada. Requer sudo para atualizar o índice.
set -o pipefail
if command -v apt-get >/dev/null; then
  apt-get update -qq 2>/dev/null || echo "(sem permissão para atualizar índice — usando cache)" >&2
  UPD=$(apt list --upgradable 2>/dev/null | grep -v '^Listing')
  echo "$UPD" | head -50
  TOTAL=$(echo "$UPD" | grep -c . ); SEC=$(echo "$UPD" | grep -ci security)
elif command -v dnf >/dev/null || command -v yum >/dev/null; then
  PM=$(command -v dnf || command -v yum)
  UPD=$($PM -q check-update 2>/dev/null | awk 'NF==3')
  echo "$UPD" | head -50
  TOTAL=$(echo "$UPD" | grep -c .); SEC=$($PM -q updateinfo list security 2>/dev/null | wc -l)
else
  echo "Gerenciador de pacotes não suportado" >&2; exit 1
fi
echo "------------------------------------------------------"
echo "Pendentes: ${TOTAL:-0} | Segurança: ${SEC:-0}"
[ "${SEC:-0}" -gt 0 ] && exit 2 || exit 0
