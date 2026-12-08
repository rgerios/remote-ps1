<#
.SYNOPSIS
    Desktop - Relatório de espaço em disco
.DESCRIPTION
    Lista todos os volumes fixos com uso e espaço livre, e as 5 maiores pastas de perfil de usuário. Sai com 2 abaixo do limite.
#>
[CmdletBinding()]
param([int]$MinFreePct = 15)

$alerta = $false
Write-Output "[VENOSAN TI] Espaço em disco - $env:COMPUTERNAME"
Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    $livrePct = [math]::Round($_.FreeSpace / $_.Size * 100, 1)
    $marca = if ($livrePct -lt $MinFreePct) { $alerta = $true; '  <-- ALERTA' } else { '' }
    Write-Output ("{0} {1,7} GB total | {2,7} GB livre | {3,5}% livre{4}" -f $_.DeviceID, [math]::Round($_.Size / 1GB, 1), [math]::Round($_.FreeSpace / 1GB, 1), $livrePct, $marca)
}

Write-Output "`nMaiores perfis de usuário (C:\Users):"
Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $bytes = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    [pscustomobject]@{ Perfil = $_.Name; GB = [math]::Round($bytes / 1GB, 2) }
} | Sort-Object GB -Descending | Select-Object -First 5 | ForEach-Object {
    Write-Output ("  {0,-25} {1,8} GB" -f $_.Perfil, $_.GB)
}
if ($alerta) { exit 2 }
