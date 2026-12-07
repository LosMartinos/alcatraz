# Starts a game client using the shared server list in network.properties.
param(
    [string]$Address,
    [int]$CallbackPort,
    [string]$Config = (Join-Path $PSScriptRoot 'network.properties'),
    [switch]$Build,
    [switch]$DryRun
)
. (Join-Path $PSScriptRoot 'scripts\common.ps1')

$network = Read-NetworkConfig $Config
$callbackHost = Select-CallbackAddress $network $Address
if (-not $CallbackPort) { $CallbackPort = $network.CallbackPort }
$servers = ($network.Servers | ForEach-Object { "http://${_}:$($network.HttpPort)" }) -join ','
$clientArgs = @("--servers=$servers", "--callback-host=$callbackHost", "--callback-port=$CallbackPort")

Write-Host "Client callback http://${callbackHost}:$CallbackPort, servers $servers"
if ($DryRun) { Write-Host "java -jar client-1.jar $($clientArgs -join ' ')"; return }
$jar = Get-ModuleJar 'client' $Build.IsPresent
& java -jar $jar @clientArgs
exit $LASTEXITCODE
