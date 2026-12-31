# Anisette v3 self-hosted stop script.
# Stops the local catalog server, the Cloudflare tunnel and the Docker container.
# Never runs docker rm, docker volume rm or docker system prune.

$ErrorActionPreference = 'Stop'
$libDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $libDir 'common.ps1')

try {
    $cfg = Get-AnisetteConfig -LibDir $libDir

    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  ANISETTE V3 - STOP SERVER AND TUNNEL'
    Write-Host '============================================================'
    Write-Host ''

    # ---------- 1. Local catalog server + helper processes ----------
    Write-Host '[1/3] Stopping local catalog server...'
    $catalogStopped = 0
    try {
        $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)
        foreach ($proc in $procs) {
            $cmd = [string]$proc.CommandLine
            if (-not $cmd) { continue }
            $isCatalog = ($cmd.IndexOf($cfg.CatalogServerScript, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
            $isWait = ($cmd.IndexOf($cfg.WaitTunnelScript, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
            $isStart = ($cmd.IndexOf((Join-Path $cfg.LibDir 'start.ps1'), [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
            if ($isCatalog -or $isWait -or $isStart) {
                try {
                    Stop-Process -Id ([int]$proc.ProcessId) -Force -ErrorAction SilentlyContinue
                    if ($isCatalog) { $catalogStopped++ }
                } catch { }
            }
        }
    } catch { }
    foreach ($file in @($cfg.CatalogPidFile, $cfg.CatalogUrlFile, $cfg.CatalogPcUrlFile)) {
        if (Test-Path -LiteralPath $file) {
            Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
        }
    }
    if ($catalogStopped -gt 0) {
        Write-Host '      Local catalog server stopped.'
    } else {
        Write-Host '      No local catalog server was running.'
    }

    # ---------- 2. Cloudflare tunnel ----------
    Write-Host '[2/3] Stopping cloudflared tunnel...'
    $tunnelStopped = 0
    if (Test-Path -LiteralPath $cfg.PidFile) {
        $pidText = ''
        try { $pidText = (Get-Content -LiteralPath $cfg.PidFile -Raw -ErrorAction SilentlyContinue).Trim() } catch { }
        $tunnelProcId = 0
        if ([int]::TryParse($pidText, [ref]$tunnelProcId)) {
            if (Test-CloudflaredPidForPort -ProcessId $tunnelProcId -Port $cfg.Port) {
                try {
                    Stop-Process -Id $tunnelProcId -Force -ErrorAction SilentlyContinue
                    $tunnelStopped++
                } catch { }
            }
        }
        Remove-Item -LiteralPath $cfg.PidFile -Force -ErrorAction SilentlyContinue
    }
    $otherStopped = Stop-CloudflaredProcessesForPort -Port $cfg.Port
    $tunnelStopped += $otherStopped
    if (Test-Path -LiteralPath $cfg.TunnelUrlFile) {
        Remove-Item -LiteralPath $cfg.TunnelUrlFile -Force -ErrorAction SilentlyContinue
    }
    if ($tunnelStopped -gt 0) {
        Write-Host '      Tunnel closed (the URL will change on next start).'
    } else {
        Write-Host '      No cloudflared tunnel for this port was running.'
    }

    # ---------- 3. Docker container ----------
    Write-Host "[3/3] Stopping container '$($cfg.Container)'..."
    $docker = Find-DockerExe
    if (-not $docker) {
        Write-Host '      Docker CLI not found: no container to stop.'
    } elseif (-not (Test-DockerEngine -DockerPath $docker -TimeoutMs 8000)) {
        Write-Host '      Docker Desktop is not responding or not running: the container is already stopped.'
    } else {
        $container = Get-ContainerInfo -DockerPath $docker -Name $cfg.Container
        if (-not $container) {
            Write-Host "      Container '$($cfg.Container)' does not exist: nothing to stop."
        } else {
            $volume = Get-ContainerDataMount -Container $container
            $stopResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('stop', '-t', '20', $cfg.Container)
            if ($stopResult.ExitCode -ne 0) {
                throw "Docker could not stop container '$($cfg.Container)': $($stopResult.Output)"
            }
            Write-Host '      Container stopped.'
            if ($volume) {
                Write-Host "      Volume '$volume' was NOT modified: ADI identity preserved."
            } else {
                Write-Host '      Docker volumes were NOT modified.'
            }
        }
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  STOP COMPLETED'
    Write-Host '============================================================'
    Write-Host '  - Local catalog server is stopped.'
    Write-Host '  - Cloudflare tunnel is closed.'
    Write-Host "  - Container '$($cfg.Container)' is not running."
    Write-Host '  - Docker volumes are intact: no ADI data was deleted.'
    Write-Host ''
    Write-Host '  Apps already signed keep working until their signing expires.'
    Write-Host '  Run start-anisette.bat to sign or refresh apps again.'
    Write-Host ''
    exit 0
} catch {
    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  STOP FAILED - see the message above.'
    Write-Host '============================================================'
    Write-Host "  ERROR: $($_.Exception.Message)"
    Write-Host ''
    exit 1
}
