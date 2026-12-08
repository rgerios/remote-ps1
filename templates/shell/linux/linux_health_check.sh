#!/usr/bin/env bash
# SYNOPSIS: Health check completo do servidor Linux
# DESCRIPTION: Uptime, carga, memória, disco, serviços com falha e portas em escuta. Sai com código 2 se houver alerta.
set -u
ALERT=0
echo "======================================================"
echo "[VENOSAN TI] Health check - $(hostname) - $(date '+%Y-%m-%d %H:%M:%S')"
echo "======================================================"
. /etc/os-release 2>/dev/null && echo "SO: ${PRETTY_NAME:-desconhecido} | Kernel: $(uname -r)"
echo "Uptime: $(uptime -p 2>/dev/null || uptime)"
CORES=$(nproc)
LOAD=$(cut -d' ' -f1 /proc/loadavg)
echo "Load (1m): $LOAD em $CORES vCPU"
awk -v l="$LOAD" -v c="$CORES" 'BEGIN{exit !(l>c)}' && { echo "[ALERTA] Load acima do nº de CPUs"; ALERT=1; }

echo; echo "--- Memória ---"
free -h | sed 's/^/  /'
MEM_PCT=$(free | awk '/Mem:/{printf "%d", ($3/$2)*100}')
[ "$MEM_PCT" -gt 90 ] && { echo "[ALERTA] Memória em ${MEM_PCT}%"; ALERT=1; }

echo; echo "--- Disco ---"
df -hP -x tmpfs -x devtmpfs -x overlay 2>/dev/null | sed 's/^/  /'
while read -r use mnt; do
  p=${use%\%}; [ "$p" -ge 85 ] 2>/dev/null && { echo "[ALERTA] $mnt em $use"; ALERT=1; }
done < <(df -P -x tmpfs -x devtmpfs -x overlay 2>/dev/null | awk 'NR>1{print $5, $6}')

if command -v systemctl >/dev/null 2>&1; then
  echo; echo "--- Serviços com falha ---"
  FAILED=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}')
  if [ -n "$FAILED" ]; then echo "$FAILED" | sed 's/^/  /'; ALERT=1; else echo "  nenhum"; fi
fi

echo; echo "--- Portas em escuta ---"
(ss -tlnH 2>/dev/null || netstat -tln 2>/dev/null) | awk '{print "  "$4}' | sort -u | head -20

echo "======================================================"
[ $ALERT -eq 1 ] && { echo "Status: ATENÇÃO"; exit 2; }
echo "Status: SAUDÁVEL"
