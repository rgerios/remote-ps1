<#
.SYNOPSIS
    Instalação e ativação remota do Lumu Desktop Agent
.DESCRIPTION
    Script otimizado para implantação em massa do agente Lumu para a TI da Venosan.
    Verifica se o agente já está instalado, baixa o instalador caso necessário e ativa com a chave corporativa.
.PARAMETER ActivationKey
    Chave da empresa no portal Lumu (substitua pelo token da Venosan).
#>

[CmdletBinding()]
param(
    [string]$ActivationKey = "VENOSAN-LUMU-PROD-KEY-CHANGE-ME",
    [string]$DownloadUrl = "https://agent-downloads.lumu.io/windows/LumuAgentSetup.msi",
    [string]$InstallerPath = "$env:TEMP\LumuAgentSetup.msi"
)

$ErrorActionPreference = "Stop"
Write-Output "======================================================"
Write-Output "[VENOSAN TI] Implantação do Lumu Desktop Agent"
Write-Output "Host: $env:COMPUTERNAME | Data: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Output "======================================================"

try {
    # 1. Verificar se o serviço Lumu já existe
    $existingService = Get-Service -Name "LumuAgentService" -ErrorAction SilentlyContinue
    if ($existingService) {
        Write-Output "[OK] O serviço LumuAgentService já está instalado nesta máquina."
        Write-Output "Status atual do serviço: $($existingService.Status)"
        if ($existingService.Status -ne "Running") {
            Write-Output "Iniciando o serviço..."
            Start-Service -Name "LumuAgentService"
        }
        return
    }

    # 2. Download do instalador MSI
    Write-Output "[1/4] Baixando instalador MSI de: $DownloadUrl"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $InstallerPath -UseBasicParsing
    Write-Output "[2/4] Download concluído com sucesso em: $InstallerPath"

    # 3. Execução silenciosa com chave de ativação
    Write-Output "[3/4] Executando instalação silenciosa..."
    $arguments = "/i `"$InstallerPath`" ACTIVATION_KEY=`"$ActivationKey`" /qn /norestart /l*v `"$env:TEMP\LumuInstall.log`""
    
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $arguments -Wait -PassThru -NoNewWindow
    
    if ($process.ExitCode -eq 0 -or $process.ExitCode -eq 3010) {
        Write-Output "[4/4] Instalação do Lumu Agent finalizada com sucesso! (ExitCode: $($process.ExitCode))"
        if ($process.ExitCode -eq 3010) {
            Write-Output "[AVISO] Reinicialização pendente recomendada pelo instalador."
        }
    } else {
        throw "A instalação falhou com código de saída: $($process.ExitCode). Verifique o log em $env:TEMP\LumuInstall.log"
    }

    # 4. Validar status do serviço
    Start-Sleep -Seconds 5
    $service = Get-Service -Name "LumuAgentService" -ErrorAction SilentlyContinue
    if ($service -and $service.Status -eq "Running") {
        Write-Output "[STATUS] Serviço LumuAgentService está ATIVO e monitorando tráfego de rede."
    } else {
        Write-Output "[STATUS] Serviço instalado. Status: $($service.Status)"
    }

    # 5. Limpeza
    if (Test-Path $InstallerPath) {
        Remove-Item -Path $InstallerPath -Force -ErrorAction SilentlyContinue
    }
}
catch {
    Write-Error "Erro na execução do script Lumu: $_"
    exit 1
}
