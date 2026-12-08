<#
.SYNOPSIS
    Auditoria de serviços críticos do Windows
.DESCRIPTION
    Verifica serviços essenciais (WinRM, Defender, Windows Update, Spooler, DNS Client) e tenta iniciar os parados.
#>
param([string[]]$Services = @('WinRM','WinDefend','wuauserv','Spooler','Dnscache'), [switch]$AutoStart)

Write-Output "[VENOSAN TI] Auditoria de serviços - $env:COMPUTERNAME"
$falhas = 0
foreach ($s in $Services) {
    $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
    if (-not $svc) { Write-Output ("{0,-12} NÃO INSTALADO" -f $s); continue }
    Write-Output ("{0,-12} {1,-8} (Startup: {2})" -f $svc.Name, $svc.Status, $svc.StartType)
    if ($svc.Status -ne 'Running') {
        $falhas++
        if ($AutoStart) {
            try { Start-Service $s -ErrorAction Stop; Write-Output "  -> iniciado" } catch { Write-Error "  -> falha ao iniciar ${s}: $_" }
        }
    }
}
if ($falhas) { Write-Output "$falhas serviço(s) fora do ar."; exit 2 }
Write-Output "Todos os serviços monitorados estão em execução."
