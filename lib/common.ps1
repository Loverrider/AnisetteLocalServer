# Shared helpers for the Anisette local server scripts (Windows PowerShell 5.1+).

$ErrorActionPreference = 'Stop'

function Get-EnvValue {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Default = $null
    )
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ($null -ne $value -and $value -ne '') { return $value }
    return $Default
}

function Get-AnisetteConfig {
    param([Parameter(Mandatory = $true)][string]$LibDir)

    $rootDir = Split-Path -Parent $LibDir
    $stateDir = Join-Path $rootDir 'state'
    $binDir = Join-Path $rootDir 'bin'

    $portText = Get-EnvValue 'ANISETTE_PORT' '6969'
    $port = 0
    if (-not [int]::TryParse($portText, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        throw "Invalid ANISETTE_PORT '$portText' (expected 1-65535)."
    }

    $dnsText = Get-EnvValue 'ANISETTE_DNS_WAIT_MIN' '30'
    $dnsMinutes = 0.0
    $dnsOk = [double]::TryParse(
        $dnsText,
        [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [ref]$dnsMinutes
    )
    if (-not $dnsOk -or $dnsMinutes -lt 0) {
        throw "Invalid ANISETTE_DNS_WAIT_MIN '$dnsText' (expected a non-negative number)."
    }

    $backend = (Get-EnvValue 'ANISETTE_BACKEND' 'macos').ToLowerInvariant()
    if (@('macos', 'windows', 'android') -notcontains $backend) {
        throw "Invalid ANISETTE_BACKEND '$backend' (expected macos, windows or android)."
    }

    $volume = [Environment]::GetEnvironmentVariable('ANISETTE_VOLUME')
    if ($null -ne $volume) {
        $volume = $volume.Trim()
        if ($volume -eq '') { $volume = $null }
    }

    $tunnelProtocol = (Get-EnvValue 'ANISETTE_TUNNEL_PROTOCOL' 'http2').ToLowerInvariant()
    if ($tunnelProtocol -eq 'none' -or $tunnelProtocol -eq '-') { $tunnelProtocol = $null }

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

    [pscustomobject]@{
        RootDir             = $rootDir
        LibDir              = $LibDir
        StateDir            = $stateDir
        BinDir              = $binDir
        Image               = Get-EnvValue 'ANISETTE_IMAGE' 'anisette-server-rs:hexfix'
        HexfixImage         = 'anisette-server-rs:hexfix'
        Container           = Get-EnvValue 'ANISETTE_CONTAINER' 'anisette-v3'
        Volume              = $volume
        Backend             = $backend
        Serial              = Get-EnvValue 'ANISETTE_SERIAL_NUMBER' 'C02000000000'
        Port                = $port
        LocalUrl            = "http://127.0.0.1:$port"
        HealthUrl           = "http://127.0.0.1:$port/v3/client_info"
        ServerName          = Get-EnvValue 'ANISETTE_SERVER_NAME' 'Anisette Locale'
        TunnelProtocol      = $tunnelProtocol
        DnsWaitMinutes      = $dnsMinutes
        NoPause             = ((Get-EnvValue 'ANISETTE_NO_PAUSE' '') -eq '1')
        NoBrowser           = ((Get-EnvValue 'ANISETTE_NO_BROWSER' '') -eq '1')
        NoUac               = ((Get-EnvValue 'ANISETTE_NO_UAC' '') -eq '1')
        CatalogFile         = Join-Path $rootDir 'anisette-servers.json'
        PidFile             = Join-Path $stateDir 'cloudflared.pid'
        TunnelUrlFile       = Join-Path $stateDir 'tunnel-url.txt'
        CloudflaredLog      = Join-Path $stateDir 'cloudflared.log'
        CatalogPidFile      = Join-Path $stateDir 'catalog-server.pid'
        CatalogUrlFile      = Join-Path $stateDir 'catalog-url.txt'
        CatalogPcUrlFile    = Join-Path $stateDir 'catalog-pc-url.txt'
        CatalogServerScript = Join-Path $LibDir 'local-catalog-server.ps1'
        CatalogLauncher     = Join-Path $LibDir 'start-local-catalog.ps1'
        WaitTunnelScript    = Join-Path $LibDir 'wait-tunnel.ps1'
        BuildImageScript    = Join-Path $LibDir 'build-hexfix-image.ps1'
        PsExe               = $psExe
    }
}

function Set-FileText {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [switch]$Ascii
    )
    $encoding = if ($Ascii) { [System.Text.Encoding]::ASCII } else { New-Object System.Text.UTF8Encoding($false) }
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function Find-DockerExe {
    $candidates = @()
    if ($env:ANISETTE_DOCKER_EXE) { $candidates += $env:ANISETTE_DOCKER_EXE }
    $cmd = Get-Command docker.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += (Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe')
    $candidates += (Join-Path $env:LOCALAPPDATA 'Docker\resources\bin\docker.exe')
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $candidate
        }
    }
    return $null
}

function Find-DockerDesktopExe {
    if ($env:ANISETTE_DOCKER_DESKTOP_EXE -and $env:ANISETTE_DOCKER_DESKTOP_EXE.ToLowerInvariant() -eq 'none') {
        return $null
    }
    $candidates = @()
    if ($env:ANISETTE_DOCKER_DESKTOP_EXE) { $candidates += $env:ANISETTE_DOCKER_DESKTOP_EXE }
    $candidates += (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe')
    $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Docker\Docker\Docker Desktop.exe')
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $candidate
        }
    }
    return $null
}

function Test-DockerEngine {
    param(
        [Parameter(Mandatory = $true)][string]$DockerPath,
        [int]$TimeoutMs = 8000
    )
    if (-not (Test-Path -LiteralPath $DockerPath -PathType Leaf)) { return $false }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $DockerPath
        $psi.Arguments = 'info --format "{{.ServerVersion}}"'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        if (-not $proc.WaitForExit($TimeoutMs)) {
            try { $proc.Kill() } catch { }
            return $false
        }
        try { $null = $proc.StandardOutput.ReadToEnd() } catch { }
        try { $null = $proc.StandardError.ReadToEnd() } catch { }
        return ($proc.ExitCode -eq 0)
    } catch {
        return $false
    }
}

function Invoke-DockerCapture {
    param(
        [Parameter(Mandatory = $true)][string]$DockerPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & $DockerPath @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    $lines = @($raw | ForEach-Object { [string]$_ })
    return [pscustomobject]@{
        ExitCode = $code
        Lines    = $lines
        Output   = (($lines -join "`n").Trim())
    }
}

function Get-ContainerInfo {
    param(
        [Parameter(Mandatory = $true)][string]$DockerPath,
        [Parameter(Mandatory = $true)][string]$Name
    )
    $result = Invoke-DockerCapture -DockerPath $DockerPath -Arguments @('inspect', $Name)
    if ($result.ExitCode -ne 0 -or -not $result.Output) { return $null }
    try {
        $parsed = $result.Output | ConvertFrom-Json
        $items = @($parsed)
        if ($items.Count -gt 0) { return $items[0] }
    } catch { }
    return $null
}

function Get-ContainerEnvValue {
    param(
        [Parameter(Mandatory = $true)]$Container,
        [Parameter(Mandatory = $true)][string]$Key
    )
    try {
        foreach ($entry in @($Container.Config.Env)) {
            if ($null -eq $entry) { continue }
            $text = [string]$entry
            $idx = $text.IndexOf('=')
            if ($idx -gt 0 -and $text.Substring(0, $idx) -eq $Key) {
                return $text.Substring($idx + 1)
            }
        }
    } catch { }
    return $null
}

function Get-ContainerDataMount {
    param([Parameter(Mandatory = $true)]$Container)
    try {
        $mount = @($Container.Mounts) | Where-Object { $_.Destination -eq '/data' } | Select-Object -First 1
        if (-not $mount) { return $null }
        if ($mount.Type -eq 'volume') { return [string]$mount.Name }
        return [string]$mount.Source
    } catch {
        return $null
    }
}

function Test-ContainerPortBinding {
    param(
        [Parameter(Mandatory = $true)]$Container,
        [Parameter(Mandatory = $true)][int]$HostPort
    )
    try {
        $bindings = $Container.HostConfig.PortBindings
        if (-not $bindings) { return $false }
        $prop = $bindings.PSObject.Properties['6969/tcp']
        if (-not $prop) { return $false }
        foreach ($binding in @($prop.Value)) {
            if ($binding -and [string]$binding.HostPort -eq "$HostPort" -and [string]$binding.HostIp -eq '127.0.0.1') {
                return $true
            }
        }
    } catch { }
    return $false
}

function Get-ImageId {
    param(
        [Parameter(Mandatory = $true)][string]$DockerPath,
        [Parameter(Mandatory = $true)][string]$Image
    )
    $result = Invoke-DockerCapture -DockerPath $DockerPath -Arguments @('image', 'inspect', $Image, '--format', '{{.Id}}')
    if ($result.ExitCode -ne 0 -or -not $result.Output) { return $null }
    return $result.Output.Trim()
}

function Resolve-AnisetteVolume {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$DockerPath,
        $ExistingContainer = $null
    )
    if ($Config.Volume) { return $Config.Volume }

    if ($ExistingContainer) {
        $existingMount = Get-ContainerDataMount -Container $ExistingContainer
        if ($existingMount) { return $existingMount }
    }

    $volResult = Invoke-DockerCapture -DockerPath $DockerPath -Arguments @('volume', 'ls', '--format', '{{.Name}}')
    $volumes = @()
    if ($volResult.ExitCode -eq 0) {
        $volumes = @($volResult.Lines | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    if (($volumes -contains 'anisette-windows-data') -and -not ($volumes -contains 'anisette-data')) {
        return 'anisette-windows-data'
    }
    return 'anisette-data'
}

function Find-CloudflaredExe {
    param([Parameter(Mandatory = $true)]$Config)
    $candidates = @()
    if ($env:CLOUDFLARED_EXE) { $candidates += $env:CLOUDFLARED_EXE }
    $candidates += (Join-Path $Config.RootDir 'cloudflared.exe')
    $candidates += (Join-Path $Config.BinDir 'cloudflared.exe')
    $candidates += (Join-Path $env:ProgramFiles 'cloudflared\cloudflared.exe')
    $candidates += (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\cloudflared.exe')
    $cmd = Get-Command cloudflared.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $candidate
        }
    }
    return $null
}

function Install-CloudflaredExe {
    param([Parameter(Mandatory = $true)]$Config)

    if (-not (Test-Path -LiteralPath $Config.BinDir)) {
        New-Item -ItemType Directory -Path $Config.BinDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $Config.StateDir)) {
        New-Item -ItemType Directory -Path $Config.StateDir -Force | Out-Null
    }

    $arch = 'amd64'
    if ($env:PROCESSOR_ARCHITECTURE -and $env:PROCESSOR_ARCHITECTURE.ToUpperInvariant() -eq 'ARM64') {
        $arch = 'arm64'
    }
    $url = "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-$arch.exe"
    $target = Join-Path $Config.BinDir 'cloudflared.exe'
    $tempFile = Join-Path $Config.StateDir 'cloudflared.download.exe'
    if (Test-Path -LiteralPath $tempFile) {
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source -fL --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 600 -o $tempFile $url
        if ($LASTEXITCODE -ne 0) {
            if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
            return $null
        }
    } else {
        try {
            Invoke-WebRequest -Uri $url -OutFile $tempFile -UseBasicParsing
        } catch {
            if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
            return $null
        }
    }

    if (-not (Test-Path -LiteralPath $tempFile) -or (Get-Item -LiteralPath $tempFile).Length -lt 1048576) {
        if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        return $null
    }
    Move-Item -LiteralPath $tempFile -Destination $target -Force
    if (-not (Test-Path -LiteralPath $target)) { return $null }
    return $target
}

function Get-CloudflaredProcessesForPort {
    param([Parameter(Mandatory = $true)][int]$Port)
    try {
        $pattern = '--url(?:=|\s+)http://127\.0\.0\.1:' + [regex]::Escape("$Port") + '(?:\s|$)'
        $procs = @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -and ($_.CommandLine -match $pattern) })
        return $procs
    } catch {
        return @()
    }
}

function Test-CloudflaredPidForPort {
    param(
        [Parameter(Mandatory = $true)][int]$ProcessId,
        [Parameter(Mandatory = $true)][int]$Port
    )
    try {
        $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction SilentlyContinue
        if (-not $proc) { return $false }
        if ([string]$proc.Name -ne 'cloudflared.exe') { return $false }
        $pattern = '--url(?:=|\s+)http://127\.0\.0\.1:' + [regex]::Escape("$Port") + '(?:\s|$)'
        return [bool]($proc.CommandLine -and ($proc.CommandLine -match $pattern))
    } catch {
        return $false
    }
}

function Stop-CloudflaredProcessesForPort {
    param([Parameter(Mandatory = $true)][int]$Port)
    $count = 0
    $killedIds = @()
    foreach ($proc in @(Get-CloudflaredProcessesForPort -Port $Port)) {
        $procId = [int]$proc.ProcessId
        try {
            Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
            $killedIds += $procId
            $count++
        } catch { }
    }
    if ($killedIds.Count -gt 0) {
        $deadline = (Get-Date).AddSeconds(3)
        while ((Get-Date) -lt $deadline) {
            $alive = @($killedIds | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
            if ($alive.Count -eq 0) { break }
            Start-Sleep -Milliseconds 150
        }
    }
    return $count
}
