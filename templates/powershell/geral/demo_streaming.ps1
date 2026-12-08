<#
.SYNOPSIS
    Demonstração de execução com log em tempo real
.DESCRIPTION
    Script inofensivo multiplataforma (Windows PowerShell 5.1 e pwsh 7) para validar o pipeline de logs.
#>
$host_ = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { [Environment]::MachineName }
Write-Output "[VENOSAN TI] Teste de pipeline em $host_"
Write-Output "PowerShell $($PSVersionTable.PSVersion) | SO: $([Environment]::OSVersion.VersionString)"
1..5 | ForEach-Object {
    Write-Output ("Etapa {0}/5 concluída - {1}" -f $_, (Get-Date -Format 'HH:mm:ss'))
    Start-Sleep -Milliseconds 700
}
Write-Warning "Exemplo de aviso (stderr) — tudo certo."
Write-Output "Pipeline validado com sucesso."
