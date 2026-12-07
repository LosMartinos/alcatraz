# Run once per laptop in an administrator PowerShell. Allows the configured TCP ports
# from the local subnet only. Run again after changing a port.
param([string]$Config = (Join-Path $PSScriptRoot 'network.properties'))
. (Join-Path $PSScriptRoot 'scripts\common.ps1')

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script in a PowerShell started as administrator.'
}
$network = Read-NetworkConfig $Config
$ports = @($network.HttpPort, $network.ClusterPort, $network.CallbackPort)
Get-NetFirewallRule -DisplayName 'Alcatraz' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'Alcatraz' -Direction Inbound -Action Allow -Protocol TCP `
    -LocalPort $ports -Profile Any -RemoteAddress LocalSubnet | Out-Null
Write-Host "Allowed inbound TCP $($ports -join ', ') from the local subnet."
