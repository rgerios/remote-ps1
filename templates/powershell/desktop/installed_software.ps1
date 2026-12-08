<#
.SYNOPSIS
    Desktop - Inventário de softwares instalados
.DESCRIPTION
    Lê as chaves de desinstalação (32 e 64 bits) e lista nome, versão, fabricante e data. Use -Filter para procurar um software específico.
#>
[CmdletBinding()]
param([string]$Filter = '*')

$chaves = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$apps = Get-ItemProperty $chaves -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -and -not $_.SystemComponent -and $_.DisplayName -like $Filter } |
    Sort-Object DisplayName -Unique

Write-Output "[VENOSAN TI] Softwares instalados - $env:COMPUTERNAME (filtro: $Filter)"
foreach ($a in $apps) {
    $data = if ($a.InstallDate -match '^\d{8}$') { [datetime]::ParseExact($a.InstallDate, 'yyyyMMdd', $null).ToString('dd/MM/yyyy') } else { '' }
    Write-Output ("{0,-55} {1,-18} {2,-28} {3}" -f $a.DisplayName.Substring(0, [math]::Min(55, $a.DisplayName.Length)), $a.DisplayVersion, $a.Publisher, $data)
}
Write-Output "Total: $(@($apps).Count) software(s)"
