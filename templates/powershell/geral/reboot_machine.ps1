<#
.SYNOPSIS
    Reinicialização programada com notificação ao usuário
.DESCRIPTION
    Reinicia o computador de forma segura com contador regressivo e aviso na tela do usuário.
    Script oficial de suporte - Venosan Brasil.
#>

[CmdletBinding()]
param(
    [int]$DelaySeconds = 60,
    [string]$Reason = "Manutenção preventiva agendada pela equipe de TI da Venosan. Salve seus trabalhos."
)

Write-Output "======================================================"
Write-Output "[VENOSAN TI] Comando de Reinicialização Remota"
Write-Output "Host: $env:COMPUTERNAME | Usuário Ativo: $env:USERNAME"
Write-Output "Tempo de espera antes do reboot: $DelaySeconds segundos"
Write-Output "======================================================"

try {
    # Agenda o shutdown com shutdown.exe
    $cmd = "shutdown.exe /r /t $DelaySeconds /c `"$Reason`" /f"
    Write-Output "Executando: $cmd"
    Invoke-Expression $cmd
    Write-Output "[OK] Reinicialização agendada com sucesso. A máquina reiniciará em $DelaySeconds segundos."
    Write-Output "Para cancelar manualmente antes do prazo, execute: shutdown.exe /a"
} catch {
    Write-Error "Falha ao agendar reinicialização: $_"
    exit 1
}
