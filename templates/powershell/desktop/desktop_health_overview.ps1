<#
.SYNOPSIS
    Desktop - Visão geral de saúde da estação
.DESCRIPTION
    Uptime, CPU, memória, disco C:, usuário logado, reboot pendente e antivírus em um único relatório. Sai com 2 se houver alerta.
#>
[CmdletBinding()]
param(
    [int]$MinFreeDiskPct = 15,
    [int]$MaxUptimeDays = 15
)

$alertas = New-Object System.Collections.Generic.List[string]
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"

$uptime = (Get-Date) - $os.LastBootUpTime
$cpu = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)
$ramTotal = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
$ramUsoPct = [math]::Round((1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize) * 100, 0)
$discoLivrePct = [math]::Round($disk.FreeSpace / $disk.Size * 100, 1)

Write-Output "[VENOSAN TI] Saúde da estação $env:COMPUTERNAME - $(Get-Date -Format 'dd/MM/yyyy HH:mm')"
Write-Output ("SO ............: {0} (build {1})" -f $os.Caption, $os.BuildNumber)
Write-Output ("Usuário logado : {0}" -f $(if ($cs.UserName) { $cs.UserName } else { 'nenhum' }))
Write-Output ("Uptime ........: {0}d {1}h {2}m" -f $uptime.Days, $uptime.Hours, $uptime.Minutes)
Write-Output ("CPU ...........: {0}%" -f $cpu)
Write-Output ("Memória .......: {0}% de {1} GB em uso" -f $ramUsoPct, $ramTotal)
Write-Output ("Disco C: ......: {0}% livre ({1} GB)" -f $discoLivrePct, [math]::Round($disk.FreeSpace / 1GB, 1))

if ($uptime.TotalDays -gt $MaxUptimeDays) { $alertas.Add("Estação ligada há $($uptime.Days) dias sem reiniciar") }
if ($discoLivrePct -lt $MinFreeDiskPct) { $alertas.Add("Pouco espaço livre em C: ($discoLivrePct%)") }
if ($ramUsoPct -gt 90) { $alertas.Add("Memória acima de 90%") }

$rebootKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
)
if ($rebootKeys | Where-Object { Test-Path $_ }) { $alertas.Add("Reinicialização pendente") }

try {
    $mp = Get-MpComputerStatus -ErrorAction Stop
    Write-Output ("Defender ......: tempo real {0} | assinaturas de {1:dd/MM/yyyy}" -f $(if ($mp.RealTimeProtectionEnabled) { 'ATIVO' } else { 'DESATIVADO' }), $mp.AntivirusSignatureLastUpdated)
    if (-not $mp.RealTimeProtectionEnabled) { $alertas.Add("Proteção em tempo real do Defender desativada") }
    if ($mp.AntivirusSignatureAge -gt 3) { $alertas.Add("Assinaturas do antivírus com $($mp.AntivirusSignatureAge) dias") }
} catch {
    $av = Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue
    Write-Output ("Antivírus .....: {0}" -f $(if ($av) { ($av.displayName -join ', ') } else { 'não identificado' }))
}

Write-Output "------------------------------------------------------"
if ($alertas.Count) {
    $alertas | ForEach-Object { Write-Output "[ALERTA] $_" }
    exit 2
}
Write-Output "Status: SAUDÁVEL"
