param(
    [Parameter(Mandatory = $true)][string]$CatalogFile,
    [string]$ServerName = 'Anisette Locale',
    [switch]$NoBrowser,
    [switch]$NoUac
)

$ErrorActionPreference = 'Stop'

$libDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$rootDir = Split-Path -Parent $libDir
$stateDir = Join-Path $rootDir 'state'
if (-not (Test-Path -LiteralPath $stateDir)) {
    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
}

$pidFile = Join-Path $stateDir 'catalog-server.pid'
$urlFile = Join-Path $stateDir 'catalog-url.txt'
$pcUrlFile = Join-Path $stateDir 'catalog-pc-url.txt'
$serverLog = Join-Path $stateDir 'catalog-server.log'
$launcherLog = Join-Path $stateDir 'catalog-launcher.log'
$serverScript = Join-Path $libDir 'local-catalog-server.ps1'
$ruleName = 'Anisette Local Catalog'
$legacyRuleName = 'Anisette Locale - Catalogo JSON'

function Write-LauncherLog {
    param([string]$Message)
    try {
        $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        Add-Content -LiteralPath $launcherLog -Value $line -Encoding UTF8
    } catch { }
}

function Stop-OldCatalogServer {
    $killedIds = @()
    try {
        $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.CommandLine -and
                $_.CommandLine.IndexOf($serverScript, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
            }
        foreach ($proc in $procs) {
            $procId = [int]$proc.ProcessId
            try {
                Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
                $killedIds += $procId
            } catch { }
        }
    } catch { }
    $deadline = (Get-Date).AddSeconds(3)
    while ((Get-Date) -lt $deadline) {
        $alive = @($killedIds | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
        if ($alive.Count -eq 0) { break }
        Start-Sleep -Milliseconds 150
    }
    foreach ($file in @($pidFile, $urlFile, $pcUrlFile)) {
        if (Test-Path -LiteralPath $file) {
            Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-LanIpAddress {
    $override = [Environment]::GetEnvironmentVariable('ANISETTE_LAN_IP')
    if ($override -and $override.Trim() -match '^\d{1,3}(\.\d{1,3}){3}$' -and $override.Trim() -ne '127.0.0.1' -and $override.Trim() -notlike '169.254.*') {
        return $override.Trim()
    }
    try {
        $routes = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $_.NextHop -ne '0.0.0.0' }
        $scored = @()
        foreach ($route in $routes) {
            $iface = Get-NetIPInterface -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
            if (-not $iface) { continue }
            $addr = Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.IPAddress -ne '127.0.0.1' -and $_.IPAddress -notlike '169.254.*' } |
                Select-Object -First 1
            if ($addr) {
                $metric = [int]$route.RouteMetric + [int]$iface.InterfaceMetric
                $alias = [string]$addr.InterfaceAlias
                if ($alias -match 'vEthernet|WSL|Hyper-V|TAP|OpenVPN|Bluetooth|Loopback|Teredo|VirtualBox|VMware') {
                    $metric += 10000
                }
                if ($addr.IPAddress -notmatch '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)') {
                    $metric += 1000
                }
                $scored += New-Object psobject -Property @{
                    Ip     = $addr.IPAddress
                    Metric = $metric
                    Alias  = $alias
                }
            }
        }
        $best = $scored | Sort-Object Metric | Select-Object -First 1
        if ($best) { return [string]$best.Ip }
    } catch { }

    try {
        $fallback = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object {
                $_.OperationalStatus -eq 'Up' -and
                $_.NetworkInterfaceType -ne 'Loopback' -and
                $_.NetworkInterfaceType -ne 'Tunnel'
            } |
            ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
            Where-Object {
                $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                $_.Address.IPAddressToString -ne '127.0.0.1' -and
                $_.Address.IPAddressToString -notlike '169.254.*'
            } |
            Select-Object -First 1
        if ($fallback) { return [string]$fallback.Address.IPAddressToString }
    } catch { }

    return $null
}

function Ensure-FirewallRule {
    if ($NoUac) { return $false }
    try {
        if (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue) { return $true }
        if (Get-NetFirewallRule -DisplayName $legacyRuleName -ErrorAction SilentlyContinue) { return $true }
    } catch { }

    try {
        $script = "New-NetFirewallRule -DisplayName '$ruleName' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 80,8080,8088,8888 -Profile Any -RemoteAddress LocalSubnet | Out-Null"
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $elevated = Start-Process -FilePath $psExe -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded)
        if ($elevated.ExitCode -eq 0) {
            Write-LauncherLog 'Firewall rule added'
            return $true
        }
        Write-LauncherLog "Firewall rule failed with exit code $($elevated.ExitCode)"
    } catch {
        Write-LauncherLog "Firewall rule not added: $($_.Exception.Message)"
    }
    return $false
}

function Test-PortFree {
    param([int]$TestPort)
    $testListener = $null
    try {
        $testListener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $TestPort)
        $testListener.Start()
        $testListener.Stop()
        return $true
    } catch {
        try { if ($testListener) { $testListener.Stop() } } catch { }
        return $false
    }
}

try {
    $catalogPath = [System.IO.Path]::GetFullPath($CatalogFile)
    if (-not (Test-Path -LiteralPath $catalogPath)) {
        Write-LauncherLog "Catalog file not found: $catalogPath"
        exit 2
    }

    $tunnelUrl = ''
    try {
        $catalog = Get-Content -LiteralPath $catalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($catalog.servers -and $catalog.servers.Count -gt 0) {
            $tunnelUrl = [string]$catalog.servers[0].address
            if (-not $ServerName -and $catalog.servers[0].name) {
                $ServerName = [string]$catalog.servers[0].name
            }
        }
    } catch {
        Write-LauncherLog "Catalog parse failed: $($_.Exception.Message)"
    }
    if (-not $ServerName) { $ServerName = 'Anisette Locale' }
    $ServerName = $ServerName -replace '"', ''

    $lanIp = Get-LanIpAddress
    if (-not $lanIp) {
        Write-LauncherLog 'No LAN IPv4 address found'
        exit 3
    }

    Stop-OldCatalogServer
    $firewallOk = Ensure-FirewallRule
    Write-LauncherLog "LAN IP $lanIp; firewall rule present: $firewallOk"

    if (-not (Test-Path -LiteralPath $serverScript)) {
        Write-LauncherLog "Server script missing: $serverScript"
        exit 4
    }

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $started = $false
    foreach ($port in @(80, 8080, 8088, 8888)) {
        if (-not (Test-PortFree -TestPort $port)) {
            Write-LauncherLog "Port $port busy, trying next"
            continue
        }

        if ($port -eq 80) {
            $lanUrl = "http://$lanIp"
            $pcUrl = 'http://127.0.0.1'
        } else {
            $lanUrl = "http://${lanIp}:$port"
            $pcUrl = "http://127.0.0.1:$port"
        }

        $startArgs = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
            '-File', ('"' + $serverScript + '"'),
            '-Port', "$port",
            '-CatalogFile', ('"' + $catalogPath + '"'),
            '-LanUrl', ('"' + $lanUrl + '"'),
            '-TunnelUrl', ('"' + $tunnelUrl + '"'),
            '-ServerName', ('"' + $ServerName + '"'),
            '-LogFile', ('"' + $serverLog + '"')
        )
        $serverProc = Start-Process -FilePath $psExe -ArgumentList $startArgs -WindowStyle Hidden -PassThru

        $healthy = $false
        $deadline = (Get-Date).AddSeconds(5)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 200
            if ($serverProc.HasExited) { break }
            try {
                $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$port/health" -UseBasicParsing -TimeoutSec 1
                if ($resp.StatusCode -eq 200 -and $resp.Content.Trim() -eq 'ok') {
                    $healthy = $true
                    break
                }
            } catch { }
        }

        if ($healthy) {
            Set-Content -LiteralPath $pidFile -Value $serverProc.Id -Encoding ASCII
            Set-Content -LiteralPath $urlFile -Value $lanUrl -Encoding ASCII
            Set-Content -LiteralPath $pcUrlFile -Value $pcUrl -Encoding ASCII
            try { Set-Clipboard -Value $lanUrl } catch {
                try { $lanUrl | clip.exe } catch { }
            }
            if (-not $NoBrowser) {
                try { Start-Process $pcUrl } catch { Write-LauncherLog "Browser open failed: $($_.Exception.Message)" }
            }
            Write-LauncherLog "Started pid=$($serverProc.Id) port=$port url=$lanUrl"
            Write-Output $lanUrl
            $started = $true
            break
        }

        try {
            if (-not $serverProc.HasExited) {
                Stop-Process -Id $serverProc.Id -Force -ErrorAction SilentlyContinue
            }
        } catch { }
        Write-LauncherLog "Port $port failed to start"
    }

    if (-not $started) {
        Write-LauncherLog 'Unable to start local catalog server'
        exit 1
    }
    exit 0
} catch {
    Write-LauncherLog "Fatal: $($_.Exception.Message)"
    exit 1
}
