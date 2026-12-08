<#
.SYNOPSIS
    Inventário completo de hardware e sistema operacional
.DESCRIPTION
    Coleta dados detalhados para o parque de máquinas da Venosan:
    Processador, Memória RAM, Placa-mãe, Discos, Placa de Vídeo e Usuário Logado.
#>

[CmdletBinding()]
param()

$cs = Get-CimInstance -ClassName Win32_ComputerSystem
$os = Get-CimInstance -ClassName Win32_OperatingSystem
$cpu = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
$bios = Get-CimInstance -ClassName Win32_Bios
$disks = Get-CimInstance -ClassName Win32_DiskDrive

$totalRamGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
$freeRamGB = [math]::Round($os.FreePhysicalMemory / 1MB, 1)

Write-Output "--- [INVENTÁRIO VENOSAN] ---"
Write-Output "Hostname:        $($cs.Name)"
Write-Output "Fabricante:      $($cs.Manufacturer)"
Write-Output "Modelo:          $($cs.Model)"
Write-Output "Número de Série: $($bios.SerialNumber)"
Write-Output "Processador:     $($cpu.Name) ($($cpu.NumberOfCores) Núcleos / $($cpu.NumberOfLogicalProcessors) Threads)"
Write-Output "Memória RAM:     $totalRamGB GB total ($freeRamGB GB livre)"
Write-Output "Sistema Op.:     $($os.Caption) (Versão $($os.Version), 64-bit: $($os.OSArchitecture))"
Write-Output "Usuário Logado:  $(if ($cs.UserName) { $cs.UserName } else { 'Nenhum usuário interativo' })"

Write-Output "`nArmazenamento Físico:"
foreach ($d in $disks) {
    $sizeGB = [math]::Round($d.Size / 1GB, 1)
    Write-Output " - Disco $($d.Index): $($d.Model) - $sizeGB GB ($($d.InterfaceType))"
}

Write-Output "`nVolumes Lógicos:"
Get-CimInstance -ClassName Win32_LogicalDisk | Where-Object { $_.DriveType -eq 3 } | ForEach-Object {
    $usedGB = [math]::Round(($_.Size - $_.FreeSpace) / 1GB, 1)
    $totalGB = [math]::Round($_.Size / 1GB, 1)
    $freePct = [math]::Round(($_.FreeSpace / $_.Size) * 100, 1)
    Write-Output " - Drive $($_.DeviceID) $usedGB GB / $totalGB GB usado ($freePct% livre, Sistema: $($_.FileSystem))"
}
Write-Output "-----------------------------------"
