# Anisette v3 self-hosted launcher: Docker container + Cloudflare quick tunnel
# + local catalog server. Never removes Docker volumes.

$ErrorActionPreference = 'Stop'
$libDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $libDir 'common.ps1')

function Wait-DockerEngine {
    param(
        [Parameter(Mandatory = $true)][string]$DockerPath,
        [int]$Tries = 60
    )
    for ($i = $Tries; $i -ge 0; $i--) {
        if (Test-DockerEngine -DockerPath $DockerPath -TimeoutMs 2500) { return $true }
        if ($i -gt 0) { Start-Sleep -Milliseconds 1500 }
    }
    return $false
}

function Test-LocalAnisetteReady {
    param([Parameter(Mandatory = $true)][string]$Url)
    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 3 -ErrorAction Stop
        return ($response.StatusCode -eq 200 -and $response.Content -match '"client_info"')
    } catch {
        return $false
    }
}

function Get-ValidExistingTunnelUrl {
    param([Parameter(Mandatory = $true)]$Config)
    if (-not (Test-Path -LiteralPath $Config.PidFile)) { return $null }
    if (-not (Test-Path -LiteralPath $Config.TunnelUrlFile)) { return $null }
    $pidText = ''
    try { $pidText = (Get-Content -LiteralPath $Config.PidFile -Raw -ErrorAction Stop).Trim() } catch { return $null }
    $tunnelProcId = 0
    if (-not [int]::TryParse($pidText, [ref]$tunnelProcId)) { return $null }
    if (-not (Test-CloudflaredPidForPort -ProcessId $tunnelProcId -Port $Config.Port)) { return $null }
    $url = ''
    try { $url = (Get-Content -LiteralPath $Config.TunnelUrlFile -Raw -ErrorAction Stop).Trim() } catch { return $null }
    if ($url -notmatch '^https://[a-z0-9-]+\.trycloudflare\.com/?$') { return $null }
    return $url.TrimEnd('/')
}

try {
    $cfg = Get-AnisetteConfig -LibDir $libDir

    if (-not (Test-Path -LiteralPath $cfg.StateDir)) {
        New-Item -ItemType Directory -Path $cfg.StateDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $cfg.StateDir)) {
        throw "Cannot create state directory: $($cfg.StateDir). Move the project to a writable folder and retry."
    }
    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        throw 'curl.exe was not found. Windows 10 1803+ includes curl; install curl or use a newer Windows build.'
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  ANISETTE V3 - START LOCAL SERVER + CLOUDFLARE TUNNEL'
    Write-Host '============================================================'
    Write-Host ''

    # ---------- 1. Docker ----------
    Write-Host '[1/5] Checking Docker...'
    $docker = Find-DockerExe
    if (-not $docker) {
        throw 'Docker was not found. Install Docker Desktop and retry: https://www.docker.com/products/docker-desktop/'
    }

    if (-not (Test-DockerEngine -DockerPath $docker -TimeoutMs 8000)) {
        $desktop = Find-DockerDesktopExe
        if (-not $desktop) {
            throw 'Docker engine is not responding and Docker Desktop could not be located. Start Docker Desktop manually and retry.'
        }
        Write-Host '      Docker Desktop is not running: starting it...'
        Start-Process -FilePath $desktop
        if (-not (Wait-DockerEngine -DockerPath $docker -Tries 80)) {
            throw 'Docker did not become ready in time. Open Docker Desktop, check WSL 2 / virtualization, and retry.'
        }
    }

    $osResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('info', '--format', '{{.OSType}}')
    if ($osResult.ExitCode -ne 0 -or $osResult.Output.ToLowerInvariant() -notmatch 'linux') {
        throw 'Docker is not using Linux containers. In Docker Desktop: Settings > General > enable the WSL 2 based engine, then switch to Linux containers.'
    }
    Write-Host '      Docker is running (Linux containers).'

    $existing = Get-ContainerInfo -DockerPath $docker -Name $cfg.Container
    $volume = Resolve-AnisetteVolume -Config $cfg -DockerPath $docker -ExistingContainer $existing

    # ---------- 2. Container ----------
    Write-Host "[2/5] Preparing container '$($cfg.Container)' (backend $($cfg.Backend), volume $volume)..."
    $recreate = $false
    $reasons = @()
    if (-not $existing) {
        $recreate = $true
        $reasons += 'container does not exist'
    } else {
        $currentImage = [string]$existing.Config.Image
        if ($currentImage -ne $cfg.Image) { $reasons += "image '$currentImage' differs from '$($cfg.Image)'" }
        $desiredImageId = Get-ImageId -DockerPath $docker -Image $cfg.Image
        if (-not $desiredImageId) {
            $reasons += "image '$($cfg.Image)' is not present locally"
        } elseif ([string]$existing.Image -ne $desiredImageId) {
            $reasons += 'image content was updated'
        }
        $currentBackend = Get-ContainerEnvValue -Container $existing -Key 'ANISETTE_BACKEND'
        if ([string]$currentBackend -ne $cfg.Backend) { $reasons += "backend '$currentBackend' differs from '$($cfg.Backend)'" }
        $currentSerial = Get-ContainerEnvValue -Container $existing -Key 'ANISETTE_SERIAL_NUMBER'
        if ([string]$currentSerial -ne $cfg.Serial) { $reasons += 'serial number setting differs' }
        $currentMount = Get-ContainerDataMount -Container $existing
        if ([string]$currentMount -ne $volume) { $reasons += "data volume '$currentMount' differs from '$volume'" }
        if (-not (Test-ContainerPortBinding -Container $existing -HostPort $cfg.Port)) {
            $reasons += "port 127.0.0.1:$($cfg.Port) mapping differs"
        }
    }

    if ($recreate) {
        if ($existing) {
            foreach ($reason in $reasons) { Write-Host "      Recreate reason: $reason" }
            Write-Host "      Recreating container (persistent volume '$volume' is preserved; no ADI data is deleted)..."
            $stopResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('stop', '-t', '20', $cfg.Container)
            if ($stopResult.ExitCode -ne 0) {
                throw "Could not stop container '$($cfg.Container)': $($stopResult.Output)"
            }
            $rmResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('rm', $cfg.Container)
            if ($rmResult.ExitCode -ne 0) {
                throw "Could not remove container '$($cfg.Container)' (volume was not touched): $($rmResult.Output)"
            }
        } else {
            Write-Host '      Container does not exist: creating it...'
        }

        $imageId = Get-ImageId -DockerPath $docker -Image $cfg.Image
        if (-not $imageId) {
            if ($cfg.Image -ieq $cfg.HexfixImage) {
                Write-Host "      Local image '$($cfg.Image)' is missing: building it from patched source..."
                Write-Host '      (first run: downloads and compiles; this can take several minutes)'
                if (-not (Test-Path -LiteralPath $cfg.BuildImageScript)) {
                    throw "Missing helper script: $($cfg.BuildImageScript)"
                }
                & $cfg.PsExe -NoProfile -ExecutionPolicy Bypass -File $cfg.BuildImageScript -Image $cfg.Image
                if ($LASTEXITCODE -ne 0) {
                    throw 'Building the local image failed. Check your internet connection and retry.'
                }
            } else {
                Write-Host "      Pulling image '$($cfg.Image)' (first run may take several minutes)..."
                $pullResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('pull', $cfg.Image)
                if ($pullResult.ExitCode -ne 0) {
                    throw "Pulling image '$($cfg.Image)' failed: $($pullResult.Output)"
                }
            }
            $imageId = Get-ImageId -DockerPath $docker -Image $cfg.Image
            if (-not $imageId) { throw "Image '$($cfg.Image)' is still missing after preparation." }
        }

        $null = Invoke-DockerCapture -DockerPath $docker -Arguments @('volume', 'create', $volume)
        $runArgs = @(
            'run', '-d', '--name', $cfg.Container,
            '--restart', 'unless-stopped',
            '--label', 'anisette.managed=true',
            '--label', "anisette.backend=$($cfg.Backend)",
            '--label', "anisette.volume=$volume",
            '-e', "ANISETTE_BACKEND=$($cfg.Backend)",
            '-e', "ANISETTE_SERIAL_NUMBER=$($cfg.Serial)",
            '-p', "127.0.0.1:$($cfg.Port):6969",
            '-v', "${volume}:/data",
            $cfg.Image
        )
        $runResult = Invoke-DockerCapture -DockerPath $docker -Arguments $runArgs
        if ($runResult.ExitCode -ne 0) {
            $extra = ''
            $listeners = @(Get-NetTCPConnection -LocalPort $cfg.Port -State Listen -ErrorAction SilentlyContinue)
            if ($listeners.Count -gt 0) {
                $extra = " Port $($cfg.Port) is already in use by PID $($listeners[0].OwningProcess)."
            }
            throw "Creating container failed.$extra $($runResult.Output)"
        }
        Write-Host "      Container created with persistent volume '$volume'."
    } else {
        if (-not $existing.State.Running) {
            $startResult = Invoke-DockerCapture -DockerPath $docker -Arguments @('start', $cfg.Container)
            if ($startResult.ExitCode -ne 0) {
                $logs = Invoke-DockerCapture -DockerPath $docker -Arguments @('logs', '--tail', '25', $cfg.Container)
                throw "Could not start container '$($cfg.Container)': $($startResult.Output)`n$($logs.Output)"
            }
        }
        Write-Host "      Existing container is active (volume '$volume' reused)."
    }

    Write-Host "[3/5] Waiting for Anisette v3 on $($cfg.LocalUrl) ..."
    Write-Host "      (first start may take up to 1 minute while the ADI identity is prepared)"
    $ready = $false
    for ($i = 0; $i -lt 120; $i++) {
        if (Test-LocalAnisetteReady -Url $cfg.HealthUrl) { $ready = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $ready) {
        $logs = Invoke-DockerCapture -DockerPath $docker -Arguments @('logs', '--tail', '30', $cfg.Container)
        throw "Anisette v3 did not answer on $($cfg.HealthUrl).`n$($logs.Output)"
    }
    try {
        $info = (Invoke-WebRequest -Uri $cfg.HealthUrl -UseBasicParsing -TimeoutSec 3).Content | ConvertFrom-Json
        Write-Host "      Server Anisette v3 (backend $($cfg.Backend)) is ready at $($cfg.LocalUrl)."
        if ($info.client_info) { Write-Host "      Profile: $($info.client_info)" }
    } catch {
        Write-Host "      Server Anisette v3 (backend $($cfg.Backend)) is ready at $($cfg.LocalUrl)."
    }

    # ---------- 3. Cloudflare tunnel ----------
    Write-Host '[4/5] Preparing Cloudflare tunnel...'
    $tunnelUrl = Get-ValidExistingTunnelUrl -Config $cfg
    if ($tunnelUrl) {
        Write-Host '      Existing cloudflared tunnel is active: reusing its URL.'
    } else {
        $oldPidOk = $false
        if (Test-Path -LiteralPath $cfg.PidFile) {
            $oldPidText = ''
            try { $oldPidText = (Get-Content -LiteralPath $cfg.PidFile -Raw -ErrorAction SilentlyContinue).Trim() } catch { }
            $oldPid = 0
            if ([int]::TryParse($oldPidText, [ref]$oldPid)) {
                if (Test-CloudflaredPidForPort -ProcessId $oldPid -Port $cfg.Port) { $oldPidOk = $true }
            }
        }
        if ($oldPidOk) {
            $oldPidText = (Get-Content -LiteralPath $cfg.PidFile -Raw).Trim()
            try { Stop-Process -Id ([int]$oldPidText) -Force -ErrorAction SilentlyContinue } catch { }
        }
        $null = Stop-CloudflaredProcessesForPort -Port $cfg.Port
        foreach ($file in @($cfg.TunnelUrlFile, $cfg.PidFile)) {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
        }

        $cfExe = Find-CloudflaredExe -Config $cfg
        if (-not $cfExe) {
            Write-Host '      cloudflared not found: downloading it automatically (about 55 MB)...'
            $cfExe = Install-CloudflaredExe -Config $cfg
            if (-not $cfExe) {
                throw "Could not download cloudflared. Download cloudflared-windows-amd64.exe manually from https://github.com/cloudflare/cloudflared/releases/latest and save it as $($cfg.BinDir)\cloudflared.exe"
            }
        }
        & $cfExe --version *> $null
        if ($LASTEXITCODE -ne 0) { throw "cloudflared is not executable: $cfExe" }
        Write-Host "      cloudflared: $cfExe"

        if (Test-Path -LiteralPath $cfg.CloudflaredLog) {
            $removed = $false
            for ($i = 0; $i -lt 8; $i++) {
                try {
                    Remove-Item -LiteralPath $cfg.CloudflaredLog -Force -ErrorAction Stop
                    $removed = $true
                    break
                } catch {
                    Start-Sleep -Milliseconds 300
                }
            }
            if (-not $removed -and (Test-Path -LiteralPath $cfg.CloudflaredLog)) {
                throw "Cannot remove old tunnel log: $($cfg.CloudflaredLog). Close stale cloudflared processes and retry."
            }
        }

        $cfArgs = @('tunnel', '--no-autoupdate', '--url', "http://127.0.0.1:$($cfg.Port)")
        if ($cfg.TunnelProtocol) { $cfArgs += @('--protocol', $cfg.TunnelProtocol) }
        $cfArgs += @('--logfile', 'cloudflared.log')
        $cfProc = Start-Process -FilePath $cfExe -ArgumentList $cfArgs -WorkingDirectory $cfg.StateDir -WindowStyle Hidden -PassThru
        if (-not $cfProc -or -not $cfProc.Id) { throw 'Could not start cloudflared.' }
        Set-FileText -Path $cfg.PidFile -Text ([string]$cfProc.Id) -Ascii

        Write-Host '      Waiting for the https://*.trycloudflare.com URL...'
        $deadline = (Get-Date).AddSeconds(60)
        $tunnelUrl = $null
        while ((Get-Date) -lt $deadline) {
            if (Test-Path -LiteralPath $cfg.CloudflaredLog) {
                try {
                    $rawLog = Get-Content -LiteralPath $cfg.CloudflaredLog -Raw -ErrorAction SilentlyContinue
                    if ($rawLog) {
                        $match = [regex]::Match($rawLog, 'https://[a-z0-9-]+\.trycloudflare\.com')
                        if ($match.Success) { $tunnelUrl = $match.Value; break }
                    }
                } catch { }
            }
            if (-not (Get-Process -Id $cfProc.Id -ErrorAction SilentlyContinue)) { break }
            Start-Sleep -Milliseconds 500
        }

        if (-not $tunnelUrl) {
            if (Test-Path -LiteralPath $cfg.CloudflaredLog) {
                Write-Host '      Last cloudflared log lines:'
                Get-Content -LiteralPath $cfg.CloudflaredLog -Tail 10 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "        $_" }
            }
            try { Stop-Process -Id $cfProc.Id -Force -ErrorAction SilentlyContinue } catch { }
            foreach ($file in @($cfg.TunnelUrlFile, $cfg.PidFile)) {
                if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
            }
            throw 'Could not obtain the Cloudflare tunnel URL.'
        }
        Set-FileText -Path $cfg.TunnelUrlFile -Text $tunnelUrl -Ascii
    }

    # ---------- 4. Catalog file + local catalog server ----------
    $catalogObject = [ordered]@{
        servers = @(
            [ordered]@{
                name    = $cfg.ServerName
                address = $tunnelUrl
            }
        )
    }
    $catalogText = ($catalogObject | ConvertTo-Json -Depth 5)
    Set-FileText -Path $cfg.CatalogFile -Text $catalogText

    $catalogUrl = $null
    $catalogPcUrl = $null
    if (Test-Path -LiteralPath $cfg.CatalogLauncher) {
        $catParams = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cfg.CatalogLauncher,
            '-CatalogFile', $cfg.CatalogFile,
            '-ServerName', $cfg.ServerName
        )
        if ($cfg.NoBrowser) { $catParams += '-NoBrowser' }
        if ($cfg.NoUac) { $catParams += '-NoUac' }
        & $cfg.PsExe @catParams | Out-Null
        $catExit = $LASTEXITCODE
        if ($catExit -eq 0 -and (Test-Path -LiteralPath $cfg.CatalogUrlFile)) {
            $catalogUrl = (Get-Content -LiteralPath $cfg.CatalogUrlFile -Raw -ErrorAction SilentlyContinue).Trim()
            if (Test-Path -LiteralPath $cfg.CatalogPcUrlFile) {
                $catalogPcUrl = (Get-Content -LiteralPath $cfg.CatalogPcUrlFile -Raw -ErrorAction SilentlyContinue).Trim()
            }
        }
    }

    if ($catalogUrl) {
        Write-Host "      Short URL for iPhone (copied to clipboard): $catalogUrl"
        Write-Host "      Catalog page on PC: $catalogPcUrl"
    } else {
        Write-Host '      [WARNING] Local catalog server was not started: use the file directly:'
        Write-Host "                $($cfg.CatalogFile)"
        try { Set-Clipboard -Value $tunnelUrl } catch {
            try { $tunnelUrl | clip.exe } catch { }
        }
    }

    # ---------- 5. Public DNS + tunnel verification ----------
    Write-Host '[5/5] Verifying public DNS and connection to Anisette v3...'
    Write-Host "      HTTPS tunnel: $tunnelUrl"
    Write-Host "      Cloudflare can take 5-25 minutes to publish DNS for a new quick tunnel."
    Write-Host "      Waiting up to $($cfg.DnsWaitMinutes) minutes without restarting the tunnel (do not close this window)."
    $tunnelHost = $tunnelUrl -replace '^https://', ''
    if (-not (Test-Path -LiteralPath $cfg.WaitTunnelScript)) {
        throw "Missing helper script: $($cfg.WaitTunnelScript)"
    }
    & $cfg.PsExe -NoProfile -ExecutionPolicy Bypass -File $cfg.WaitTunnelScript -HostName $tunnelHost -TimeoutMinutes $cfg.DnsWaitMinutes -IntervalSeconds 10
    $waitExit = $LASTEXITCODE
    if ($waitExit -ne 0) {
        Write-Host ''
        Write-Host '============================================================'
        Write-Host '  TUNNEL CREATED - CLOUDFLARE DNS STILL PENDING'
        Write-Host '============================================================'
        Write-Host ''
        if ($catalogUrl) {
            Write-Host "  Short URL for iPhone (already copied): $catalogUrl"
            Write-Host "  Catalog page on PC: $catalogPcUrl"
            Write-Host ''
        }
        Write-Host "  HTTPS tunnel URL: $tunnelUrl"
        Write-Host ''
        Write-Host '  Cloudflare is taking longer than expected to publish this quick tunnel hostname.'
        Write-Host '  The tunnel is STILL ACTIVE: do NOT run stop-anisette.bat.'
        Write-Host '  You can run start-anisette.bat again to resume waiting on the same URL,'
        Write-Host '  or retry the same URL in SideStore in a few minutes.'
        exit 2
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  ANISETTE V3 READY - TUNNEL VERIFIED'
    Write-Host '============================================================'
    Write-Host ''
    if ($catalogUrl) {
        Write-Host '  SHORT URL FOR IPHONE (copied to clipboard):'
        Write-Host ''
        Write-Host "      $catalogUrl"
        Write-Host ''
        Write-Host '  Open it in Safari on the iPhone, or scan the QR code in the catalog'
        Write-Host '  page already open on the PC:'
        Write-Host "      $catalogPcUrl"
        Write-Host ''
    } else {
        Write-Host '  HTTPS tunnel URL:'
        Write-Host "      $tunnelUrl"
        Write-Host ''
    }
    Write-Host '  The public tunnel is connected to Anisette v3.'
    Write-Host '  The URL changes only when the tunnel is recreated (after stop or PC restart).'
    Write-Host ''
    Write-Host '  SIDE STORE (iPhone):'
    Write-Host '    1. Open the short URL in Safari and download anisette-servers.json'
    Write-Host "       (or transfer $($cfg.CatalogFile) to the iPhone)."
    Write-Host '    2. SideStore: Settings > Anisette Servers > + > select the JSON > Import.'
    Write-Host "    3. Select '$($cfg.ServerName)' and disable Enable Auto Rotation."
    Write-Host '    4. Settings > User Customizations: On-Device Anisette OFF.'
    Write-Host '    5. Anisette Client Configuration > Remote Server Sync > Fetch, then Save as Overrides.'
    Write-Host '    6. Reset adi.pb with "Keep header customizations" checked.'
    Write-Host '    7. Force-close SideStore, reopen it and sign in with Apple ID (trusted-device 2FA).'
    Write-Host '       SideStore must include the sign-in fixes described in fix-20970/README.md.'
    Write-Host ''
    Write-Host '  Keep the PC awake and Docker Desktop running while you need it.'
    Write-Host '  Stop everything with stop-anisette.bat.'
    Write-Host "  Docker volume '$volume' is always preserved (ADI identity)."
    Write-Host "  Tunnel URL saved in: $($cfg.TunnelUrlFile)"
    Write-Host ''

    if ($cfg.NoPause) { exit 0 }
    exit 0
} catch {
    Write-Host ''
    Write-Host '============================================================'
    Write-Host '  START FAILED - see the message above.'
    Write-Host '============================================================'
    Write-Host "  ERROR: $($_.Exception.Message)"
    Write-Host ''
    exit 1
}
