# Starts the registration server that network.properties assigns to this laptop.
param(
    [string]$Address,
    [string]$Config = (Join-Path $PSScriptRoot 'network.properties'),
    [switch]$Build,
    [switch]$DryRun,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs
)
. (Join-Path $PSScriptRoot 'scripts\common.ps1')

$network = Read-NetworkConfig $Config
$own = Select-ServerAddress $network $Address
$peers = ($network.Servers | ForEach-Object { '{0}[{1}]' -f $_, $network.ClusterPort }) -join ','
$serverArgs = @(
    "--server.port=$($network.HttpPort)",
    "--alcatraz.cluster.bind-address=$own",
    "--alcatraz.cluster.port=$($network.ClusterPort)",
    "--alcatraz.cluster.peers=$peers"
) + @($ExtraArgs | Where-Object { $_ })

Write-Host "Server on ${own}: HTTP $($network.HttpPort), cluster $($network.ClusterPort), peers $peers"
if ($DryRun) { Write-Host "java -jar server-1.jar $($serverArgs -join ' ')"; return }
$jar = Get-ModuleJar 'server' $Build.IsPresent
& java -jar $jar @serverArgs
exit $LASTEXITCODE
