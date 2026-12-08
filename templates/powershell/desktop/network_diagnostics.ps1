<#
.SYNOPSIS
    Desktop - Diagnóstico de rede da estação
.DESCRIPTION
    Adaptadores ativos, IP, gateway e DNS; testa gateway, resolução de nomes e acesso HTTPS. Sai com 2 se algum teste falhar.
#>
[CmdletBinding()]
param(
    [string]$TestHost = 'www.venosan.com.br',
    [string[]]$InternalHosts = @()
)

$falhas = 0
Write-Output "[VENOSAN TI] Rede - $env:COMPUTERNAME"
Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' } | ForEach-Object {
    Write-Output ("Adaptador {0} ({1})" -f $_.InterfaceAlias, $_.NetAdapter.LinkSpeed)
    Write-Output ("  IPv4 ....: {0}" -f ($_.IPv4Address.IPAddress -join ', '))
    Write-Output ("  Gateway .: {0}" -f ($_.IPv4DefaultGateway.NextHop -join ', '))
    Write-Output ("  DNS .....: {0}" -f ($_.DNSServer.ServerAddresses -join ', '))
}
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
$testes = @()
if ($gw) { $testes += [pscustomobject]@{ Nome = "Ping gateway $gw"; Ok = (Test-Connection $gw -Count 2 -Quiet) } }
try { [void](Resolve-DnsName $TestHost -ErrorAction Stop); $dns = $true } catch { $dns = $false }
$testes += [pscustomobject]@{ Nome = "DNS $TestHost"; Ok = $dns }
$testes += [pscustomobject]@{ Nome = "HTTPS ${TestHost}:443"; Ok = (Test-NetConnection $TestHost -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue) }
foreach ($h in $InternalHosts) { $testes += [pscustomobject]@{ Nome = "Ping $h"; Ok = (Test-Connection $h -Count 1 -Quiet) } }

Write-Output "`nTestes:"
foreach ($t in $testes) {
    if (-not $t.Ok) { $falhas++ }
    Write-Output ("  [{0}] {1}" -f $(if ($t.Ok) { ' OK ' } else { 'FALHA' }), $t.Nome)
}
if ($falhas) { exit 2 }
