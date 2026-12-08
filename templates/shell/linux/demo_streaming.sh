#!/usr/bin/env bash
# SYNOPSIS: Demonstração de execução com log em tempo real
# DESCRIPTION: Script inofensivo para validar o pipeline de logs (stdout, stderr e exit code).
echo "[VENOSAN TI] Teste de pipeline em $(hostname)"
echo "Kernel: $(uname -sr) | Usuário: $(whoami)"
for i in 1 2 3 4 5; do
  echo "Etapa $i/5 concluída - $(date +%H:%M:%S)"
  sleep 0.7
done
echo "Exemplo de aviso em stderr — tudo certo." >&2
echo "Pipeline validado com sucesso."
