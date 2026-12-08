<#
.SYNOPSIS
    Limpeza de arquivos temporários e cache do Windows
.DESCRIPTION
    Remove arquivos temporários em C:\Windows\Temp, lixeira e pastas temporárias de usuários para liberar espaço.
#>

[CmdletBinding()]
param()

Write-Output "======================================================"
Write-Output "[VENOSAN TI] Limpeza de Arquivos Temporários"
Write-Output "Host: $env:COMPUTERNAME | Data: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Output "======================================================"

$beforeDisk = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace

# 1. Limpar C:\Windows\Temp
Write-Output "[1/3] Limpando pasta C:\Windows\Temp..."
Get-ChildItem -Path "$env:SystemRoot\Temp" -Recurse -Force -ErrorAction SilentlyContinue | 
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# 2. Limpar Temp do Usuário atual
Write-Output "[2/3] Limpando pasta de temporários do usuário..."
Get-ChildItem -Path "$env:TEMP" -Recurse -Force -ErrorAction SilentlyContinue | 
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# 3. Limpar Cache do Windows Update (SoftwareDistribution\Download)
Write-Output "[3/3] Limpando cache do Windows Update..."
Get-ChildItem -Path "$env:SystemRoot\SoftwareDistribution\Download" -Recurse -Force -ErrorAction SilentlyContinue | 
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# 4. Esvaziar Lixeira
Clear-RecycleBin -Force -ErrorAction SilentlyContinue

$afterDisk = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace
$freedMB = [math]::Round(($afterDisk - $beforeDisk) / 1MB, 2)

Write-Output "------------------------------------------------------"
if ($freedMB -gt 0) {
    Write-Output "Concluído com sucesso! Espaço liberado: $freedMB MB"
} else {
    Write-Output "Concluído. O sistema já estava com os temporários limpos."
}
Write-Output "Espaço livre atual no C: $([math]::Round($afterDisk / 1GB, 2)) GB"
Write-Output "------------------------------------------------------"
