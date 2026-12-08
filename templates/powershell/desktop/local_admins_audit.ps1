<#
.SYNOPSIS
    Desktop - Auditoria de administradores locais
.DESCRIPTION
    Lista os membros do grupo Administradores (por SID, independe do idioma) e sinaliza contas fora da lista permitida. Sai com 2 se houver conta não autorizada.
#>
[CmdletBinding()]
param(
    [string[]]$Allowed = @('Administrator', 'Administrador', 'Domain Admins', 'Admins. do domínio')
)

Write-Output "[VENOSAN TI] Administradores locais - $env:COMPUTERNAME"
$grupo = Get-LocalGroup -SID 'S-1-5-32-544'
try {
    $membros = Get-LocalGroupMember -Group $grupo -ErrorAction Stop
} catch {
    # Get-LocalGroupMember falha com SIDs órfãos; usa ADSI como alternativa
    $adsi = [ADSI]"WinNT://$env:COMPUTERNAME/$($grupo.Name),group"
    $membros = @($adsi.Invoke('Members')) | ForEach-Object {
        [pscustomobject]@{ Name = $_.GetType().InvokeMember('AdsPath', 'GetProperty', $null, $_, $null) -replace '^WinNT://', ''; ObjectClass = $_.GetType().InvokeMember('Class', 'GetProperty', $null, $_, $null); PrincipalSource = 'ADSI' }
    }
}
$naoAutorizados = 0
foreach ($m in $membros) {
    $curto = ($m.Name -split '[\\/]')[-1]
    $ok = $Allowed -contains $curto
    if (-not $ok) { $naoAutorizados++ }
    Write-Output ("{0} {1,-45} {2,-6} {3}" -f $(if ($ok) { '  ' } else { '!!' }), $m.Name, $m.ObjectClass, $m.PrincipalSource)
}
Write-Output "Total: $(@($membros).Count) | fora da lista permitida: $naoAutorizados"
if ($naoAutorizados) { exit 2 }
