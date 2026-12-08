<#
.SYNOPSIS
    Desktop - Impressoras e fila de impressão
.DESCRIPTION
    Lista impressoras instaladas, impressora padrão, status e trabalhos presos na fila. Use -ClearStuckJobs para limpar trabalhos com erro.
#>
[CmdletBinding()]
param([switch]$ClearStuckJobs)

Write-Output "[VENOSAN TI] Impressão - $env:COMPUTERNAME"
Write-Output "Spooler: $((Get-Service Spooler).Status)"
$padrao = (Get-CimInstance Win32_Printer -Filter 'Default=True').Name
foreach ($p in Get-Printer) {
    $jobs = @(Get-PrintJob -PrinterName $p.Name -ErrorAction SilentlyContinue)
    $presos = @($jobs | Where-Object { $_.JobStatus -match 'Error|Blocked|Paused' })
    Write-Output ("{0} {1,-40} {2,-10} fila: {3} (com erro: {4})" -f $(if ($p.Name -eq $padrao) { '*' } else { ' ' }), $p.Name, $p.PrinterStatus, $jobs.Count, $presos.Count)
    if ($ClearStuckJobs -and $presos) {
        $presos | Remove-PrintJob
        Write-Output "  -> $($presos.Count) trabalho(s) removido(s)"
    }
}
Write-Output "(* = impressora padrão)"
