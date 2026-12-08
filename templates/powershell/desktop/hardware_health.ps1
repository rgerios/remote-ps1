<#
.SYNOPSIS
    Desktop - Saúde de discos físicos e bateria
.DESCRIPTION
    Estado de saúde (SMART) dos discos físicos e, em notebooks, capacidade atual da bateria versus capacidade de fábrica. Sai com 2 se houver degradação.
#>
[CmdletBinding()]
param([int]$MinBatteryHealthPct = 60)

$alerta = $false
Write-Output "[VENOSAN TI] Hardware - $env:COMPUTERNAME"
Get-PhysicalDisk | ForEach-Object {
    $marca = if ($_.HealthStatus -ne 'Healthy') { $alerta = $true; '  <-- ALERTA' } else { '' }
    Write-Output ("Disco {0,-35} {1,-5} {2,7} GB  {3}/{4}{5}" -f $_.FriendlyName, $_.MediaType, [math]::Round($_.Size / 1GB), $_.HealthStatus, $_.OperationalStatus, $marca)
}

$bat = Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue
if ($bat) {
    $full = Get-CimInstance -Namespace root/wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
    $design = Get-CimInstance -Namespace root/wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
    Write-Output ("Bateria: {0}% de carga" -f $bat.EstimatedChargeRemaining)
    if ($full -and $design -and $design.DesignedCapacity) {
        $saude = [math]::Round($full.FullChargedCapacity / $design.DesignedCapacity * 100, 0)
        Write-Output "Saúde da bateria: $saude% da capacidade original"
        if ($saude -lt $MinBatteryHealthPct) { $alerta = $true; Write-Output "[ALERTA] Bateria degradada." }
    }
} else {
    Write-Output "Sem bateria (desktop)."
}
if ($alerta) { exit 2 }
