# Shared helpers for the start scripts. Dot-source this file; do not run it.
$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot

function Read-NetworkConfig([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Missing $Path. Copy network.properties.example to network.properties and enter the server addresses."
    }
    $values = @{ 'http.port' = '8080'; 'cluster.port' = '7800'; 'callback.port' = '9001' }
    $known = @('server1', 'server2', 'http.port', 'cluster.port', 'callback.port')
    foreach ($line in Get-Content -LiteralPath $Path) {
        $text = $line.Trim()
        if ($text -eq '' -or $text.StartsWith('#')) { continue }
        $parts = $text.Split('=', 2)
        $key = $parts[0].Trim()
        if ($parts.Count -ne 2 -or $known -notcontains $key) { throw "Invalid line in ${Path}: $text" }
        $values[$key] = $parts[1].Trim()
    }
    foreach ($key in 'server1', 'server2') {
        if ($values[$key] -notmatch '^((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)$' `
                -or $values[$key] -like '127.*') {
            throw "$key in $Path must be a non-loopback IPv4 address, found '$($values[$key])'."
        }
    }
    if ($values['server1'] -eq $values['server2']) { throw "server1 and server2 in $Path must differ." }
    foreach ($key in 'http.port', 'cluster.port', 'callback.port') {
        $port = 0
        if (-not [int]::TryParse($values[$key], [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
            throw "$key in $Path must be a port number."
        }
    }
    [pscustomobject]@{
        Servers      = @($values['server1'], $values['server2'])
        HttpPort     = [int]$values['http.port']
        ClusterPort  = [int]$values['cluster.port']
        CallbackPort = [int]$values['callback.port']
    }
}

function Get-LocalAddresses {
    @(Get-NetIPAddress -AddressFamily IPv4 |
        Where-Object { $_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike '127.*' })
}

function Format-Addresses($Addresses) {
    ($Addresses | ForEach-Object { "  $($_.IPAddress)  ($($_.InterfaceAlias))" }) -join "`n"
}

function ConvertTo-Number([string]$Address) {
    $bytes = ([System.Net.IPAddress]::Parse($Address)).GetAddressBytes()
    [array]::Reverse($bytes)
    [System.BitConverter]::ToUInt32($bytes, 0)
}

function Test-SameSubnet([string]$First, [string]$Second, [int]$PrefixLength) {
    $size = [math]::Pow(2, 32 - $PrefixLength)
    [math]::Floor((ConvertTo-Number $First) / $size) -eq [math]::Floor((ConvertTo-Number $Second) / $size)
}

# A server must bind to the address that the shared list names for it.
function Select-ServerAddress($Config, [string]$Requested) {
    $local = Get-LocalAddresses
    $own = @($local | Where-Object { $Config.Servers -contains $_.IPAddress } | ForEach-Object { $_.IPAddress })
    if ($Requested) {
        if ($own -notcontains $Requested) {
            throw "-Address $Requested must be listed in network.properties and belong to this laptop."
        }
        return $Requested
    }
    if ($own.Count -eq 1) { return $own[0] }
    if ($own.Count -gt 1) { throw "Both server addresses belong to this laptop. Choose one with -Address." }
    throw ("Neither server address ($($Config.Servers -join ', ')) belongs to this laptop. " +
        "Update network.properties. Local addresses:`n$(Format-Addresses $local)")
}

# The address other laptops use to reach this client. Never guessed when ambiguous.
function Select-CallbackAddress($Config, [string]$Requested) {
    $local = Get-LocalAddresses
    $nearby = @($local | Where-Object {
            $entry = $_
            @($Config.Servers | Where-Object { Test-SameSubnet $entry.IPAddress $_ $entry.PrefixLength }).Count -gt 0
        })
    if ($Requested) {
        if (@($local | ForEach-Object { $_.IPAddress }) -notcontains $Requested) {
            throw "-Address $Requested is not an address of this laptop:`n$(Format-Addresses $local)"
        }
        if (@($nearby | ForEach-Object { $_.IPAddress }) -notcontains $Requested) {
            Write-Warning "$Requested is not in the same subnet as a listed server. Other laptops may not reach it."
        }
        return $Requested
    }
    # On a server laptop, the listed address is the one the others already use.
    $own = @($local | Where-Object { $Config.Servers -contains $_.IPAddress })
    if ($own.Count -eq 1) { return $own[0].IPAddress }
    if ($nearby.Count -eq 1) { return $nearby[0].IPAddress }
    throw ("Cannot choose the hotspot address ($($nearby.Count) adapters match the server subnet). " +
        "Check network.properties or pass -Address with one of:`n$(Format-Addresses $local)")
}

# Returns the module's JAR, building it when it is missing or -Build was given.
function Get-ModuleJar([string]$Module, [bool]$Build) {
    $jar = Join-Path $RepoRoot "$Module\target\$Module-1.jar"
    if ($Build -or -not (Test-Path -LiteralPath $jar)) {
        if ($Module -eq 'client' -and -not (Test-Path (Join-Path $RepoRoot 'vendor\alcatraz-java\alcatraz-lib.jar'))) {
            throw 'Missing vendor\alcatraz-java\alcatraz-lib.jar. Copy the course library there first.'
        }
        Write-Host "Building $Module ..."
        & mvn -q -f (Join-Path $RepoRoot 'pom.xml') -pl $Module package -DskipTests | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Build failed. A running $Module keeps its JAR locked; close it first." }
    }
    $jar
}
