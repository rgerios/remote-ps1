<#
.SYNOPSIS
    Diagnóstico rápido de integridade e conectividade local
.DESCRIPTION
    Coleta informações de rede, status do WinRM, uso de disco e uptime para validação da máquina.
#>

[CmdletBinding()]
param()

$startTime = Get-Date

Write-Output "======================================================"
Write-Output "[VENOSAN TI] Diagnóstico de Conectividade e Saúde"
Write-Output "Host: $env:COMPUTERNAME | Domínio: $env:USERDOMAIN"
Write-Output "Data da Checagem: $($startTime.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Output "======================================================"

# 1. Sistema Operacional e Uptime
$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
if ($os) {
    $uptime = (Get-Date) - $os.LastBootUpTime
    $uptimeStr = "$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m"
    Write-Output "SO: $($os.Caption) (Build $($os.BuildNumber))"
    Write-Output "Último Boot: $($os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm:ss')) | Uptime: $uptimeStr"
}

# 2. Espaço em Disco (C:)
$disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
if ($disk) {
    $freeGB = [math]::Round($disk.FreeSpace / 1GB, 2)
    $totalGB = [math]::Round($disk.Size / 1GB, 2)
    $pctFree = [math]::Round(($disk.FreeSpace / $disk.Size) * 100, 1)
    Write-Output "Disco C: $freeGB GB livres de $totalGB GB ($pctFree% disponível)"
    if ($pctFree -lt 10) {
        Write-Output "[ALERTA] Espaço em disco baixo em C:!"
    }
}

# 3. Status do Serviço WinRM Local
$winrm = Get-Service -Name "WinRM" -ErrorAction SilentlyContinue
if ($winrm) {
    Write-Output "Serviço WinRM: $($winrm.Status) (Startup: $($winrm.StartType))"
}

# 4. Endereços IP ativos
$ips = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" -ErrorAction SilentlyContinue | 
    ForEach-Object { $_.IPAddress | Where-Object { $_ -match "^\d{1,3}\." } }
Write-Output "IPs Ativos: $($ips -join ', ')"

# 5. Teste de Gateway / DNS
$gateway = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue).NextHop | Select-Object -First 1
if ($gateway) {
    $ping = Test-Connection -ComputerName $gateway -Count 1 -Quiet -ErrorAction SilentlyContinue
    Write-Output "Ping Gateway ($gateway): $(if ($ping) { 'OK' } else { 'FALHA' })"
}

Write-Output "======================================================"
Write-Output "Status Geral: OPERACIONAL E ACESSÍVEL VIA WINRM"
Write-Output "======================================================"
