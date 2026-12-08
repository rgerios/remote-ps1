<#
.SYNOPSIS
    Desktop - Verificação de reinicialização pendente
.DESCRIPTION
    Checa Component Based Servicing, Windows Update, renomeação de arquivos pendente e cliente SCCM. Sai com 2 se precisar reiniciar.
#>
[CmdletBinding()]
param()

$motivos = @()
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $motivos += 'Component Based Servicing' }
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $motivos += 'Windows Update' }
$pfr = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
if ($pfr.PendingFileRenameOperations) { $motivos += 'Renomeação de arquivos pendente' }
try {
    $ccm = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName CCM_ClientUtilities -MethodName DetermineIfRebootPending -ErrorAction Stop
    if ($ccm.RebootPending -or $ccm.IsHardRebootPending) { $motivos += 'SCCM/ConfigMgr' }
} catch { Write-Verbose 'Cliente SCCM não presente' }

$boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
Write-Output "[VENOSAN TI] $env:COMPUTERNAME - último boot: $($boot.ToString('dd/MM/yyyy HH:mm'))"
if ($motivos) {
    Write-Output "REINICIALIZAÇÃO PENDENTE: $($motivos -join ', ')"
    exit 2
}
Write-Output "Nenhuma reinicialização pendente."
