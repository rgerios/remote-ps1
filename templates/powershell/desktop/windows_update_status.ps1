<#
.SYNOPSIS
    Desktop - Status do Windows Update
.DESCRIPTION
    Últimas atualizações instaladas, serviço do Windows Update e (opcional) busca de atualizações pendentes via COM. Sai com 2 se a última atualização tiver mais de 45 dias.
#>
[CmdletBinding()]
param(
    [int]$MaxDaysSinceUpdate = 45,
    [switch]$SearchPending
)

Write-Output "[VENOSAN TI] Windows Update - $env:COMPUTERNAME"
$svc = Get-Service wuauserv
Write-Output "Serviço wuauserv: $($svc.Status) (Startup: $($svc.StartType))"

$hotfixes = Get-HotFix | Where-Object InstalledOn | Sort-Object InstalledOn -Descending
Write-Output "`nÚltimas atualizações instaladas:"
$hotfixes | Select-Object -First 8 | ForEach-Object {
    Write-Output ("  {0:dd/MM/yyyy}  {1,-10} {2}" -f $_.InstalledOn, $_.HotFixID, $_.Description)
}

if ($SearchPending) {
    Write-Output "`nBuscando atualizações pendentes (pode levar alguns minutos)..."
    $session = New-Object -ComObject Microsoft.Update.Session
    $result = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0")
    Write-Output "Pendentes: $($result.Updates.Count)"
    foreach ($u in $result.Updates) { Write-Output "  - $($u.Title)" }
}

$ultima = $hotfixes | Select-Object -First 1
if (-not $ultima) { Write-Output "Nenhum hotfix registrado."; exit 2 }
$dias = [int]((Get-Date) - $ultima.InstalledOn).TotalDays
Write-Output "`nÚltima atualização há $dias dia(s)."
if ($dias -gt $MaxDaysSinceUpdate) { Write-Output "[ALERTA] Estação desatualizada."; exit 2 }
