<#
.SYNOPSIS
    Desktop - Status do Microsoft Defender
.DESCRIPTION
    Proteção em tempo real, idade das assinaturas, última varredura e ameaças detectadas nos últimos 7 dias. Sai com 2 se houver problema.
#>
[CmdletBinding()]
param([int]$MaxSignatureAgeDays = 3)

Write-Output "[VENOSAN TI] Microsoft Defender - $env:COMPUTERNAME"
try {
    $s = Get-MpComputerStatus -ErrorAction Stop
} catch {
    Write-Output "Defender indisponível (outro antivírus pode estar ativo)."
    Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue |
        ForEach-Object { Write-Output "Antivírus registrado: $($_.displayName)" }
    exit 0
}
$problemas = 0
$linhas = [ordered]@{
    'Antivírus habilitado'        = $s.AntivirusEnabled
    'Proteção em tempo real'      = $s.RealTimeProtectionEnabled
    'Proteção contra adulteração' = $s.IsTamperProtected
    'Monitoramento de comportamento' = $s.BehaviorMonitorEnabled
}
foreach ($k in $linhas.Keys) {
    if (-not $linhas[$k]) { $problemas++ }
    Write-Output ("{0,-32}: {1}" -f $k, $(if ($linhas[$k]) { 'OK' } else { 'DESATIVADO' }))
}
Write-Output ("{0,-32}: {1} dia(s) (versão {2})" -f 'Idade das assinaturas', $s.AntivirusSignatureAge, $s.AntivirusSignatureVersion)
Write-Output ("{0,-32}: {1}" -f 'Última varredura rápida', $s.QuickScanEndTime)
if ($s.AntivirusSignatureAge -gt $MaxSignatureAgeDays) { $problemas++ }

$ameacas = Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddDays(-7) }
Write-Output "Ameaças detectadas (7 dias)     : $(@($ameacas).Count)"
foreach ($a in $ameacas) {
    $nome = (Get-MpThreat -ThreatID $a.ThreatID -ErrorAction SilentlyContinue).ThreatName
    Write-Output ("  - {0:dd/MM HH:mm} {1} em {2}" -f $a.InitialDetectionTime, $nome, ($a.Resources -join '; '))
    $problemas++
}
if ($problemas) { exit 2 }
