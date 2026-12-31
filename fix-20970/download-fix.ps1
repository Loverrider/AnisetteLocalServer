param(
    [string]$OutputDirectory = $PSScriptRoot
)

# Download the optional SideStore sign-in fix IPA and iloader, verifying SHA-256.

$ErrorActionPreference = 'Stop'

$targetDir = if ($OutputDirectory) { $OutputDirectory } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not (Test-Path -LiteralPath $targetDir)) {
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
}

$files = @(
    [pscustomobject]@{
        Name = 'SideStore-login-fix.ipa'
        Url  = 'https://github.com/GordonFreem3n/sidestore-login-fix/releases/download/v1.2-fix/SideStore.ipa'
        Hash = 'd87c63973ac99b27f29fc7d79962f10c5af3bb752dee37e496633e59bf5a673c'
    },
    [pscustomobject]@{
        Name = 'iloader-windows-x64.exe'
        Url  = 'https://github.com/nab138/iloader/releases/download/v2.4.8/iloader-windows-x64.exe'
        Hash = '86ecaf74112a3bc210c49b129a01978edc20e93dc00f2e28081bc8cc3346ecb6'
    }
)

$curl = Get-Command curl.exe -ErrorAction SilentlyContinue

foreach ($item in $files) {
    $target = Join-Path $targetDir $item.Name
    $needsDownload = $true
    if (Test-Path -LiteralPath $target) {
        $existingHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingHash -eq $item.Hash) {
            Write-Host "[OK] $($item.Name) already present and verified."
            $needsDownload = $false
        } else {
            Write-Host "[WARN] $($item.Name) exists but checksum differs; downloading again."
        }
    }

    if ($needsDownload) {
        $temp = Join-Path $targetDir ($item.Name + '.download')
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        Write-Host "Downloading $($item.Name)..."
        if ($curl) {
            & $curl.Source -fL --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 600 -o $temp $item.Url
            if ($LASTEXITCODE -ne 0) {
                if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
                Write-Host "[ERROR] Download failed: $($item.Name)"
                exit 1
            }
        } else {
            try {
                Invoke-WebRequest -Uri $item.Url -OutFile $temp -UseBasicParsing
            } catch {
                if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
                Write-Host "[ERROR] Download failed: $($item.Name) ($($_.Exception.Message))"
                exit 1
            }
        }

        $actual = (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $item.Hash) {
            Write-Host "[ERROR] SHA-256 mismatch for $($item.Name)."
            Write-Host "        expected: $($item.Hash)"
            Write-Host "        actual:   $actual"
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
            exit 1
        }
        Move-Item -LiteralPath $temp -Destination $target -Force
        Write-Host "[OK] $($item.Name) downloaded and verified."
    }
}

Write-Host 'All sign-in fix files are ready.'
exit 0
