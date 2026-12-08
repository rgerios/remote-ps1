<#
.SYNOPSIS
    Desktop - Status de criptografia BitLocker
.DESCRIPTION
    Mostra o estado do BitLocker em cada volume e os protetores de chave configurados. Sai com 2 se o volume do sistema não estiver protegido.
#>
[CmdletBinding()]
param()

Write-Output "[VENOSAN TI] BitLocker - $env:COMPUTERNAME"
try {
    $vols = Get-BitLockerVolume -ErrorAction Stop
} catch {
    Write-Output "Módulo BitLocker indisponível nesta edição do Windows: $($_.Exception.Message)"
    exit 2
}
$sistemaProtegido = $false
foreach ($v in $vols) {
    $prot = ($v.KeyProtector | ForEach-Object { $_.KeyProtectorType }) -join ', '
    Write-Output ("{0,-4} {1,-22} {2,-12} {3,5}%  protetores: {4}" -f $v.MountPoint, $v.VolumeStatus, $v.ProtectionStatus, $v.EncryptionPercentage, $(if ($prot) { $prot } else { 'nenhum' }))
    if ($v.MountPoint -eq $env:SystemDrive -and $v.ProtectionStatus -eq 'On') { $sistemaProtegido = $true }
}
if (-not $sistemaProtegido) { Write-Output "[ALERTA] Volume do sistema sem proteção BitLocker."; exit 2 }
