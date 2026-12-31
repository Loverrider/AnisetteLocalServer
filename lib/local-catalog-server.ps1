param(
    [Parameter(Mandatory = $true)][int]$Port,
    [Parameter(Mandatory = $true)][string]$CatalogFile,
    [Parameter(Mandatory = $true)][string]$LanUrl,
    [string]$TunnelUrl = '',
    [string]$ServerName = 'Anisette Locale',
    [string]$LogFile = ''
)

$ErrorActionPreference = 'Stop'

function Write-ServerLog {
    param([string]$Message)
    if ($LogFile) {
        try {
            $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
            Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
        } catch { }
    }
}

try {
    $catalogPath = [System.IO.Path]::GetFullPath($CatalogFile)
    $libDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $qrPath = Join-Path $libDir 'qrcode.min.js'
    $qrJs = ''
    if (Test-Path -LiteralPath $qrPath) {
        $qrJs = [System.IO.File]::ReadAllText($qrPath, [System.Text.Encoding]::UTF8)
    }

    $jsonPreview = ''
    try {
        $jsonPreview = [System.IO.File]::ReadAllText($catalogPath, [System.Text.Encoding]::UTF8)
    } catch { }

    Add-Type -AssemblyName System.Web
    $lanEnc = [System.Web.HttpUtility]::HtmlEncode($LanUrl)
    $lanHost = $LanUrl
    try { $lanHost = ([System.Uri]$LanUrl).Authority } catch { }
    $lanHostEnc = [System.Web.HttpUtility]::HtmlEncode($lanHost)
    $tunnelEnc = [System.Web.HttpUtility]::HtmlEncode($TunnelUrl)
    $jsonEnc = [System.Web.HttpUtility]::HtmlEncode($jsonPreview)
    $serverNameEnc = [System.Web.HttpUtility]::HtmlEncode($ServerName)

    $template = @'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Anisette Local - JSON Catalog</title>
<style>
:root { color-scheme: light dark; --bg:#f4f1ea; --card:#fffdf8; --ink:#18201c; --muted:#5d665f; --accent:#0c7a57; --accent2:#e2f3ea; --border:#d7ddd4; }
@media (prefers-color-scheme: dark) { :root { --bg:#0f1412; --card:#171d1a; --ink:#f1f5f2; --muted:#a9b4ae; --accent:#43c59a; --accent2:#1e332a; --border:#2c3832; } }
* { box-sizing:border-box; }
body { margin:0; padding:24px 16px 40px; background:var(--bg); color:var(--ink); font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif; line-height:1.45; }
.wrap { max-width:760px; margin:0 auto; }
.tag { display:inline-block; font-size:12px; letter-spacing:.12em; text-transform:uppercase; font-weight:700; color:var(--accent); background:var(--accent2); padding:6px 10px; border-radius:999px; }
h1 { margin:12px 0 4px; font-size:clamp(26px,5vw,38px); line-height:1.08; letter-spacing:-.02em; }
.sub { margin:0 0 18px; color:var(--muted); font-size:15px; }
.card { background:var(--card); border:1px solid var(--border); border-radius:20px; padding:20px; margin-top:14px; box-shadow:0 8px 30px rgba(0,0,0,.06); }
.urlbox { display:flex; flex-wrap:wrap; gap:10px; align-items:center; }
.url { font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:clamp(24px,6vw,42px); font-weight:800; letter-spacing:-.02em; word-break:break-all; }
button, .btn { appearance:none; border:0; cursor:pointer; font:inherit; font-weight:700; border-radius:14px; padding:13px 18px; text-decoration:none; display:inline-block; }
.copy { background:var(--accent2); color:var(--accent); margin-left:auto; }
.dl { background:var(--accent); color:#fff; font-size:18px; width:100%; text-align:center; padding:16px 18px; }
.grid { display:grid; grid-template-columns:minmax(0,1fr) auto; gap:20px; align-items:center; }
@media (max-width:640px) { .grid { grid-template-columns:1fr; } #qrwrap { justify-self:center; } }
#qrcode { background:#fff; padding:10px; border-radius:14px; width:196px; height:196px; display:flex; align-items:center; justify-content:center; color:#141a17; font-size:12px; }
#qrcode img, #qrcode canvas { display:block; width:176px !important; height:176px !important; }
.hint { color:var(--muted); font-size:14px; margin:10px 0 0; }
.tunnel { font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:13px; color:var(--muted); word-break:break-all; }
ol { margin:8px 0 0; padding-left:22px; }
li { margin:6px 0; }
details { margin-top:16px; }
summary { cursor:pointer; color:var(--muted); font-weight:600; }
pre { background:var(--bg); border:1px solid var(--border); border-radius:12px; padding:12px; overflow:auto; font-size:12px; }
.foot { margin-top:16px; font-size:12px; color:var(--muted); }
</style>
</head>
<body>
<div class="wrap">
  <span class="tag">Anisette Local &middot; JSON catalog</span>
  <h1>Download the catalog on your iPhone</h1>
  <p class="sub">Local catalog server running on this PC. Use it only to download the updated <strong>anisette-servers.json</strong>.</p>

  <div class="card">
    <div class="grid">
      <div>
        <div class="hint" style="margin:0 0 6px">Address to open in Safari on the iPhone (type it or scan the QR code):</div>
        <div class="urlbox">
          <span class="url" id="url">{{LAN_URL}}</span>
          <button class="copy" id="copy" type="button">Copy</button>
        </div>
        <p class="hint">Works on the local network: PC and iPhone on the same Wi-Fi or hotspot. In Safari you can also type just <strong>{{LAN_HOST}}</strong> (without http://). If the QR code or local address does not open on the iPhone, transfer <strong>anisette-servers.json</strong> another way (Files, email, cloud) and import it from Files.</p>
      </div>
      <div id="qrwrap"><div id="qrcode"></div></div>
    </div>
    <div style="margin-top:18px">
      <a class="dl" id="download" href="/anisette-servers.json" download="anisette-servers.json">Download anisette-servers.json</a>
      <p class="hint">On the iPhone tap the button and save the file to <strong>Files</strong>, then in SideStore: Settings &rarr; Anisette Servers &rarr; + &rarr; Import.</p>
    </div>
  </div>

  <div class="card">
    <strong>After importing in SideStore</strong>
    <ol>
      <li>Select <strong>{{SERVER_NAME}}</strong> and disable <strong>Enable Auto Rotation</strong>.</li>
      <li>Settings &rarr; User Customizations: <strong>On-Device Anisette OFF</strong>.</li>
      <li><strong>Anisette Client Configuration &rarr; Remote Server Sync &rarr; Fetch</strong>, then <strong>Save as Overrides</strong>.</li>
      <li><strong>Reset adi.pb</strong> with <strong>Keep header customizations</strong> checked, force-close SideStore, reopen it and sign in with Apple ID.</li>
    </ol>
    <p class="hint">Sign-in requires a SideStore build with the login fixes described in <strong>fix-20970/README.md</strong>. If sign-in fails right after a new tunnel, wait for the DNS check in the PC window to finish.</p>
  </div>

  <details>
    <summary>Technical details</summary>
    <p class="hint">Current HTTPS tunnel: <span class="tunnel">{{TUNNEL_URL}}</span></p>
    <pre id="json">{{JSON_PREVIEW}}</pre>
  </details>
  <p class="foot">Temporary local server: stop it with stop-anisette.bat or shut down the PC.</p>
</div>
<script>{{QR_JS}}</script>
<script>
(function () {
  var url = document.getElementById('url').textContent.trim();
  var btn = document.getElementById('copy');
  function flash(text) { btn.textContent = text; setTimeout(function () { btn.textContent = 'Copy'; }, 1600); }
  btn.addEventListener('click', function () {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(url).then(function () { flash('Copied'); }, function () { flash('Copy manually'); });
    } else {
      var r = document.createRange(); r.selectNodeContents(document.getElementById('url'));
      var s = window.getSelection(); s.removeAllRanges(); s.addRange(r);
      try { document.execCommand('copy'); flash('Copied'); } catch (e) { flash('Copy manually'); }
    }
  });
  try {
    if (typeof QRCode !== 'undefined') {
      new QRCode(document.getElementById('qrcode'), { text: url, width: 176, height: 176, colorDark: '#141a17', colorLight: '#ffffff', correctLevel: QRCode.CorrectLevel.M });
    }
  } catch (e) {
    document.getElementById('qrcode').textContent = 'QR unavailable';
  }
})();
</script>
</body>
</html>
'@

    $page = $template
    $page = $page.Replace('{{LAN_URL}}', $lanEnc)
    $page = $page.Replace('{{LAN_HOST}}', $lanHostEnc)
    $page = $page.Replace('{{TUNNEL_URL}}', $tunnelEnc)
    $page = $page.Replace('{{JSON_PREVIEW}}', $jsonEnc)
    $page = $page.Replace('{{SERVER_NAME}}', $serverNameEnc)
    $page = $page.Replace('{{QR_JS}}', $qrJs)
    $pageBytes = [System.Text.Encoding]::UTF8.GetBytes($page)

    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $Port)
    $listener.Start()
    Write-ServerLog "Listening on 0.0.0.0:$Port lan=$LanUrl tunnel=$TunnelUrl server=$ServerName"

    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $client.NoDelay = $true
            $stream = $client.GetStream()
            $stream.ReadTimeout = 600
            $stream.WriteTimeout = 3000
            $buffer = New-Object byte[] 4096
            $requestText = ''
            for ($i = 0; $i -lt 4; $i++) {
                try {
                    $read = $stream.Read($buffer, 0, $buffer.Length)
                } catch {
                    break
                }
                if ($read -le 0) { break }
                $requestText += [System.Text.Encoding]::ASCII.GetString($buffer, 0, $read)
                if ($requestText.Contains("`r`n`r`n") -or $requestText.Contains("`n`n")) { break }
            }

            $firstLine = ($requestText -split "`r?`n")[0]
            $parts = @()
            if ($firstLine) { $parts = $firstLine.Split(' ') }
            $method = 'GET'
            $rawPath = '/'
            if ($parts.Count -ge 2) {
                $method = $parts[0].ToUpperInvariant()
                $rawPath = $parts[1]
            }
            $path = ($rawPath -split '\?')[0]

            $status = '200 OK'
            $contentType = 'text/html; charset=utf-8'
            $body = $pageBytes
            $extraHeaders = ''

            if ($path -eq '/' -or $path -eq '/index.html') {
                $body = $pageBytes
            } elseif ($path -eq '/anisette-servers.json' -or $path -eq '/a.json' -or $path -eq '/a') {
                $contentType = 'application/json; charset=utf-8'
                $extraHeaders = "Content-Disposition: attachment; filename=""anisette-servers.json""`r`n"
                try {
                    $body = [System.IO.File]::ReadAllBytes($catalogPath)
                } catch {
                    $status = '500 Internal Server Error'
                    $contentType = 'text/plain; charset=utf-8'
                    $body = [System.Text.Encoding]::UTF8.GetBytes('Catalog file not available')
                }
            } elseif ($path -eq '/health') {
                $contentType = 'text/plain; charset=utf-8'
                $body = [System.Text.Encoding]::UTF8.GetBytes('ok')
            } elseif ($path -eq '/favicon.ico') {
                $status = '204 No Content'
                $contentType = 'image/x-icon'
                $body = @()
            } else {
                $status = '404 Not Found'
                $contentType = 'text/plain; charset=utf-8'
                $body = [System.Text.Encoding]::UTF8.GetBytes('Not found')
            }

            $header = "HTTP/1.1 $status`r`nContent-Type: $contentType`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n${extraHeaders}`r`n"
            $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
            $stream.Write($headerBytes, 0, $headerBytes.Length)
            if ($method -ne 'HEAD' -and $body.Length -gt 0) {
                $stream.Write($body, 0, $body.Length)
            }
            $stream.Flush()
        } catch {
            Write-ServerLog "Request error: $($_.Exception.Message)"
        } finally {
            try { $client.Close() } catch { }
        }
    }
} catch {
    Write-ServerLog "Fatal: $($_.Exception.Message)"
    exit 1
}
