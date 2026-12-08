#!/usr/bin/env bash
# SYNOPSIS: Inventário de hardware e software Linux
# DESCRIPTION: CPU, memória, discos, interfaces de rede, pacotes instalados e virtualização.
echo "--- [INVENTÁRIO VENOSAN] $(hostname -f 2>/dev/null || hostname) ---"
. /etc/os-release 2>/dev/null; echo "SO:            ${PRETTY_NAME:-?}"
echo "Kernel:        $(uname -r) ($(uname -m))"
echo "CPU:           $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs) x $(nproc)"
echo "Memória:       $(free -h | awk '/Mem:/{print $2}')"
echo "Virtualização: $(systemd-detect-virt 2>/dev/null || echo desconhecida)"
[ -r /sys/class/dmi/id/product_serial ] && echo "Serial:        $(cat /sys/class/dmi/id/product_serial)"
echo; echo "Discos:"
lsblk -dno NAME,SIZE,TYPE,MODEL 2>/dev/null | sed 's/^/  /'
echo; echo "Rede:"
ip -br addr 2>/dev/null | sed 's/^/  /'
echo; echo -n "Pacotes instalados: "
if command -v dpkg >/dev/null; then dpkg -l | grep -c '^ii'; elif command -v rpm >/dev/null; then rpm -qa | wc -l; else echo "?"; fi
