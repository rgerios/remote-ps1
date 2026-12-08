<#
.SYNOPSIS
    Desktop - Programas na inicialização
.DESCRIPTION
    Lista itens de inicialização (Run/RunOnce, pasta Inicializar) e tarefas agendadas disparadas no logon, úteis para lentidão e persistência suspeita.
#>
[CmdletBinding()]
param()

Write-Output "[VENOSAN TI] Inicialização - $env:COMPUTERNAME"
Write-Output "`n-- Itens de inicialização --"
Get-CimInstance Win32_StartupCommand | Sort-Object Location | ForEach-Object {
    Write-Output ("{0,-30} {1,-12} {2}" -f $_.Name, $_.User, $_.Command)
}
Write-Output "`n-- Tarefas agendadas no logon/boot (fora da Microsoft) --"
Get-ScheduledTask | Where-Object {
    $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*' -and
    ($_.Triggers | Where-Object { $_.CimClass.CimClassName -in 'MSFT_TaskLogonTrigger', 'MSFT_TaskBootTrigger' })
} | ForEach-Object {
    $acao = ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)".Trim() }) -join ' ; '
    Write-Output ("{0,-40} {1}" -f ($_.TaskPath + $_.TaskName), $acao)
}
