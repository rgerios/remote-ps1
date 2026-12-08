<#
.SYNOPSIS
    Desktop - Erros críticos nos logs de eventos
.DESCRIPTION
    Resume eventos Críticos e de Erro dos logs System e Application nas últimas horas, agrupados por origem, com as ocorrências mais recentes.
#>
[CmdletBinding()]
param([int]$Hours = 24, [int]$Top = 10)

$inicio = (Get-Date).AddHours(-$Hours)
Write-Output "[VENOSAN TI] Eventos críticos/erro nas últimas $Hours h - $env:COMPUTERNAME"
$eventos = Get-WinEvent -FilterHashtable @{ LogName = 'System', 'Application'; Level = 1, 2; StartTime = $inicio } -ErrorAction SilentlyContinue
if (-not $eventos) { Write-Output "Nenhum evento crítico ou de erro."; exit 0 }

Write-Output "Total: $(@($eventos).Count) evento(s)`n`nPor origem:"
$eventos | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First $Top | ForEach-Object {
    Write-Output ("  {0,5}x  {1}" -f $_.Count, $_.Name)
}
Write-Output "`nMais recentes:"
$eventos | Select-Object -First $Top | ForEach-Object {
    $msg = ($_.Message -split "`n")[0]
    if ($msg.Length -gt 120) { $msg = $msg.Substring(0, 120) + '...' }
    Write-Output ("  {0:dd/MM HH:mm} [{1}] {2} (ID {3}): {4}" -f $_.TimeCreated, $_.LevelDisplayName, $_.ProviderName, $_.Id, $msg)
}
if ($eventos | Where-Object Level -eq 1) { exit 2 }
