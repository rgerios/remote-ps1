<#
.SYNOPSIS
    Desktop - Sincronismo de horário (NTP)
.DESCRIPTION
    Exibe a fonte de horário do w32time e mede o desvio em relação a uma referência. Desvio alto quebra Kerberos e logon no domínio.
#>
[CmdletBinding()]
param(
    [string]$Reference = 'time.windows.com',
    [int]$MaxOffsetSeconds = 120
)

Write-Output "[VENOSAN TI] Horário - $env:COMPUTERNAME"
Write-Output "Hora local ...: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') ($((Get-TimeZone).Id))"
Write-Output "Serviço ......: $((Get-Service w32time).Status)"
Write-Output "Fonte ........: $((w32tm /query /source) -join ' ')"
$amostra = w32tm /stripchart /computer:$Reference /samples:1 /dataonly 2>&1 | Select-String -Pattern '([+-]\d+\.\d+)s' | Select-Object -Last 1
if ($amostra) {
    $offset = [double]$amostra.Matches[0].Groups[1].Value
    Write-Output ("Desvio .......: {0:N3}s em relação a {1}" -f $offset, $Reference)
    if ([math]::Abs($offset) -gt $MaxOffsetSeconds) { Write-Output "[ALERTA] Desvio acima de $MaxOffsetSeconds s."; exit 2 }
} else {
    Write-Output "Não foi possível medir o desvio contra $Reference."
}
