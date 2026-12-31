param(
    [string]$Image = 'anisette-server-rs:hexfix',
    [string]$Commit = 'ef28f019cfe71f88e28de6a68eedaec1d0ab635b',
    [string]$BaseImage = 'ghcr.io/fdkevin0/anisette-server-rs:latest'
)

# Build the local Anisette image with the PR #33 hex identifier patch
# (accepts both hex and Base64 V3 identifiers used by SideStore 0.7.0-alpha),
# reusing the upstream runtime assets as the final image base.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Remove-WorkDir {
    param([string]$Path)
    try {
        if ($Path -and (Test-Path -LiteralPath $Path)) {
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

$docker = Find-DockerExe
if (-not $docker) {
    Write-Host '[ERROR] docker.exe not found.'
    exit 1
}

$tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
if (-not (Test-Path -LiteralPath $tarExe)) {
    Write-Host '[ERROR] tar.exe not found (Windows 10 1803 or newer is required).'
    exit 1
}
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
    Write-Host '[ERROR] curl.exe not found (Windows 10 1803 or newer includes it).'
    exit 1
}

$workDir = Join-Path $env:TEMP ('anisette-hexfix-build-' + [guid]::NewGuid().ToString('N'))
$srcDir = Join-Path $workDir 'src'
$archive = Join-Path $workDir 'source.tar.gz'
Remove-WorkDir $workDir
New-Item -ItemType Directory -Path $srcDir -Force | Out-Null

$url = "https://codeload.github.com/fdkevin0/anisette-server-rs/tar.gz/$Commit"
Write-Host "Downloading patched source (commit $($Commit.Substring(0, 8)), PR #33 hex identifier)..."
& curl.exe -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 300 -o $archive $url
if ($LASTEXITCODE -ne 0) {
    Write-Host '[ERROR] Source download failed. Check your internet connection.'
    Remove-WorkDir $workDir
    exit 1
}

& $tarExe -xzf $archive -C $srcDir --strip-components=1
if ($LASTEXITCODE -ne 0) {
    Write-Host '[ERROR] Source extraction failed.'
    Remove-WorkDir $workDir
    exit 1
}

$protocol = Join-Path $srcDir 'crates\anisette\src\protocol.rs'
$hasPatch = $false
if (Test-Path -LiteralPath $protocol) {
    $hasPatch = [bool](Select-String -LiteralPath $protocol -Pattern 'Simple::LENGTH' -Quiet)
}
if (-not $hasPatch) {
    Write-Host '[ERROR] The downloaded source does not contain the expected hex identifier patch.'
    Remove-WorkDir $workDir
    exit 1
}

$dockerfile = @"
FROM rust:1.100.1-bookworm AS build
RUN apt-get update && apt-get install -y --no-install-recommends cmake clang libclang-dev ninja-build \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates ./crates
RUN cargo build --locked --release -p anisette-server --bin anisette-server

FROM $BaseImage
COPY --from=build /src/target/release/anisette-server /usr/local/bin/anisette-server
"@
$dockerfilePath = Join-Path $srcDir 'Dockerfile.hexfix'
Set-Content -LiteralPath $dockerfilePath -Value $dockerfile -Encoding ASCII

Write-Host 'Building the local Docker image (the first build can take several minutes)...'
& $docker build --progress=plain -f $dockerfilePath -t $Image $srcDir
$buildExit = $LASTEXITCODE
Remove-WorkDir $workDir
if ($buildExit -ne 0) {
    Write-Host "[ERROR] Building image '$Image' failed (exit $buildExit)."
    exit 1
}

foreach ($backend in @('macos', 'windows')) {
    & $docker run --rm $Image --backend $backend --check *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] Verification '$Image --backend $backend --check' failed."
        exit 1
    }
}

Write-Host "Local image '$Image' is ready and verified (macos + windows backends)."
exit 0
