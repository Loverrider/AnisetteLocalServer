# Anisette v3 self-hosted for SideStore (Windows + Docker + Cloudflare Tunnel)

A local, self-hosted **Anisette v3** server for **SideStore** on Windows, with a
free Cloudflare Quick Tunnel (`*.trycloudflare.com`) and a small local catalog
page (HTML + QR code) that serves `anisette-servers.json` to the iPhone.

No cloud hosting, no paid service, no Mac, and no Cloudflare account required.
Everything runs on your Windows PC with Docker Desktop.

> **Unofficial project.** Not affiliated with Apple, SideStore, Cloudflare or
> the upstream Anisette server projects. Apple private APIs change frequently;
> sign-in fixes may need updates over time.

## How it works

```
iPhone (SideStore)
  |
  |  HTTPS  https://<random>.trycloudflare.com
  v
cloudflared.exe (Windows process, hidden)
  |
  |  HTTP  http://127.0.0.1:6969  (loopback only)
  v
Docker container: anisette-server-rs:hexfix --backend macos
(base ghcr.io/fdkevin0/anisette-server-rs + hex identifier patch PR #33)
  |
  v
Named Docker volume (default: anisette-data, mounted at /data)
(ADI identity + provisioning state; never deleted by these scripts)

Optional local catalog:
iPhone Safari -> http://<PC-LAN-IP> (port 80, fallback 8080/8088/8888)
  -> local PowerShell server serving catalog HTML + QR + anisette-servers.json
```

The PC automatically opens the local catalog page in the browser
(`http://127.0.0.1`): it shows the short LAN URL for the iPhone, a QR code and
a button to download `anisette-servers.json`.

### Why a custom image and the macOS backend?

As of December 2026, SideStore 0.7.0-alpha sign-in hits several Apple-side
changes:

- **Hex identifier patch (PR #33)**: SideStore 0.7.0 sends V3 provisioning
  identifiers as 32 hex digits; upstream accepted only Base64 and failed with
  `InvalidIdentifier`. The local `anisette-server-rs:hexfix` image is built
  from the PR #33 commit and accepts both formats.
- **macOS backend (default)**: Apple rejects Android anisette profiles
  (`-80045`) and Windows profiles at the final Xcode token step (`-80046`).
  The server therefore defaults to `ANISETTE_BACKEND=macos`, returning the
  macOS client profile:
  `<MacBookPro16,2> <Mac OS X;26.7.1;25G241> <com.apple.AuthKit/1 (com.apple.akd/1.0)>`.
  `windows` and `android` remain selectable but may fail SideStore sign-in.
- **Client-side `-20970`**: the official SideStore 0.7.0-alpha still omits app
  identity headers on GrandSlam requests. The server cannot add them for the
  client. Use the optional patched SideStore build documented in
  [`fix-20970/README.md`](fix-20970/README.md) installed with iloader 2.4.8+.
- **Serial number**: the container uses `ANISETTE_SERIAL_NUMBER=C02000000000`
  by default to avoid `-29004` environment mismatch on new V3 identities.

## Requirements

- Windows 10 1803+ or Windows 11 (x64 or ARM64).
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) with
  **Linux containers** (WSL 2 backend recommended).
- Windows PowerShell 5.1 (built into Windows) and `curl.exe` (built into
  Windows 10 1803+).
- Internet access (first run builds the image and downloads `cloudflared.exe`).
- An iPhone with SideStore and Wi-Fi/cellular access.
- Optional sign-in fix: iloader 2.4.8+ and the patched SideStore IPA in
  `fix-20970/`.

No Mac, Xcode, Apple Developer account or Cloudflare account is needed.

## Quick start

1. Clone or download this repository to any folder (spaces and drive letters
   do not matter; the scripts locate paths relative to themselves).
2. Double-click **`start-anisette.bat`**.
   - First run: downloads and builds the local Docker image
     `anisette-server-rs:hexfix` (can take several minutes).
   - Starts (or creates, preserving the volume) the container `anisette-v3`.
   - Downloads `cloudflared.exe` into `bin/` if missing and starts a Quick
     Tunnel using HTTP/2 (more reliable on iPhone hotspots than QUIC).
   - Writes a fresh `anisette-servers.json` and starts the local catalog page.
   - Waits for Cloudflare DNS publication of the new tunnel hostname and
     verifies `/v3/client_info` through the public tunnel.
3. Keep the PC awake and Docker Desktop running while you use SideStore.
4. To stop everything, double-click **`stop-anisette.bat`**.

> Quick Tunnel hostnames can take **5-25 minutes** to appear in DNS
> (Cloudflare side). The script waits up to 30 minutes by default
> (`ANISETTE_DNS_WAIT_MIN`). If the wait expires, the tunnel stays active;
> run `start-anisette.bat` again to resume waiting on the same URL. Do not run
> `stop-anisette.bat` while waiting for DNS.

The tunnel URL changes whenever the tunnel is recreated (after `stop` or a PC
restart). Re-download and re-import `anisette-servers.json` after a new start.

## SideStore setup on the iPhone

The official SideStore 0.7.0-alpha fails with `-20970`; install the patched
build from [`fix-20970/README.md`](fix-20970/README.md) first (or use a
compatible community build that includes SideSign PR #14 / `-20970` fix).
Same bundle ID means it can be installed **over** the existing SideStore with
the same Apple ID, preserving data and already installed apps such as Spotify.

1. Make sure the iPhone and PC can reach each other:
   - On the same Wi-Fi/LAN, open the catalog URL shown by the script in Safari.
   - With the iPhone acting as hotspot, the phone may be unable to reach the
     PC due to hotspot client isolation. In that case transfer
     `anisette-servers.json` to the iPhone by Files/email/cloud/AirDrop and
     import it from Files; or set `ANISETTE_LAN_IP` to a reachable address.
2. In Safari download `anisette-servers.json`.
3. SideStore -> **Settings -> Anisette Servers** -> `+` -> choose the JSON ->
   **Import**.
4. Select the imported server (`Anisette Locale` by default) and disable
   **Enable Auto Rotation**.
5. SideStore -> **Settings -> User Customizations**:
   - **On-Device Anisette**: OFF.
   - **Anisette Client Configuration -> Remote Server Sync**: tap **Fetch**,
     then **Save as Overrides**.
   - **Reset adi.pb** with **Keep header customizations** checked.
6. Force-close SideStore and reopen it.
7. Verify **LocalDevVPN** is connected and Wi-Fi/cellular is active.
8. Sign in with Apple ID. Use the 2FA code from a **trusted device**
   (SMS 2FA can return HTTP 403 with some profiles).
9. After sign-in choose the team and run **My Apps -> Refresh** on your apps.

When the tunnel URL changes: import the fresh JSON, select the server again,
then repeat Fetch -> Save as Overrides -> Reset `adi.pb` (Keep headers) ->
force-close -> reopen. Existing app signatures remain valid for 7 days.

## Stopping and data persistence

`stop-anisette.bat` stops only:

- the local catalog server,
- the `cloudflared` process for this port,
- the Docker container `anisette-v3` (`docker stop`).

It **never** runs `docker rm`, `docker volume rm`, or `docker system prune`.
The named Docker volume (ADI identity + provisioning state) is preserved.
`start-anisette.bat` may recreate the container (without `-v`) when the image,
backend, serial, volume or port setting changes, always keeping the named
volume.

Volume selection order (when `ANISETTE_VOLUME` is not set):

1. Volume currently mounted at `/data` by existing container `anisette-v3`.
2. Legacy `anisette-windows-data` if present and `anisette-data` does not exist
   (backward compatibility with older installs).
3. Default `anisette-data`.

## Configuration (environment variables)

All variables are optional.

| Variable | Default | Effect |
| --- | --- | --- |
| `ANISETTE_BACKEND` | `macos` | Anisette backend: `macos`, `windows` or `android`. Use `macos` for SideStore 0.7.0 sign-in. |
| `ANISETTE_IMAGE` | `anisette-server-rs:hexfix` | Docker image name. If missing locally, the default image is built by `lib/build-hexfix-image.ps1`. |
| `ANISETTE_CONTAINER` | `anisette-v3` | Docker container name. |
| `ANISETTE_VOLUME` | auto | Named Docker volume for `/data`. Never deleted by the scripts. |
| `ANISETTE_PORT` | `6969` | Host loopback port (`127.0.0.1:<port>` -> container `6969`). |
| `ANISETTE_SERIAL_NUMBER` | `C02000000000` | Serial passed to V3 identities to avoid `-29004`. |
| `ANISETTE_SERVER_NAME` | `Anisette Locale` | Server name written into `anisette-servers.json` and shown in catalog. |
| `ANISETTE_TUNNEL_PROTOCOL` | `http2` | cloudflared protocol (`http2`, `quic`, or `none` to omit the flag). |
| `ANISETTE_DNS_WAIT_MIN` | `30` | Max minutes to wait for public tunnel DNS. |
| `ANISETTE_LAN_IP` | auto | Force the LAN IPv4 used for the local catalog/QR page. |
| `ANISETTE_DOCKER_EXE` | auto | Explicit path to `docker.exe`. |
| `ANISETTE_DOCKER_DESKTOP_EXE` | auto | Explicit path to `Docker Desktop.exe`; value `none` disables auto-start. |
| `CLOUDFLARED_EXE` | auto | Explicit path to `cloudflared.exe`. |
| `ANISETTE_NO_PAUSE=1` | off | Do not pause at the end (automation/tests). |
| `ANISETTE_NO_BROWSER=1` | off | Do not open the catalog page in the browser. |
| `ANISETTE_NO_UAC=1` | off | Do not attempt firewall rule creation via UAC. |

Example (PowerShell):

```powershell
$env:ANISETTE_PORT = '6970'
$env:ANISETTE_NO_BROWSER = '1'
.\start-anisette.bat
```

## Local catalog server

`lib/start-local-catalog.ps1` picks the best IPv4 default-route address (or
`ANISETTE_LAN_IP`), adds a Windows Firewall inbound rule limited to
`LocalSubnet` (existing legacy rule is also accepted), and starts
`lib/local-catalog-server.ps1` hidden on the first free port among `80`,
`8080`, `8088`, `8888`.

Endpoints:

- `/` - catalog page with LAN URL, QR code, download button and instructions.
- `/anisette-servers.json`, `/a.json`, `/a` - download/JSON with
  `Content-Disposition: attachment`.
- `/health` - `ok` (used for startup readiness).

The page, QR code and `anisette-servers.json` use the current LAN IP and the
current tunnel URL. If the iPhone cannot open the local URL (common with
iPhone Personal Hotspot client isolation), transfer the file manually or set
`ANISETTE_LAN_IP`.

## Repository layout

| Path | Purpose |
| --- | --- |
| `start-anisette.bat`, `stop-anisette.bat` | Double-click wrappers; all logic is in `lib/start.ps1` / `lib/stop.ps1`. |
| `lib/common.ps1` | Shared config, Docker, volume, cloudflared and process helpers. |
| `lib/start.ps1` | Portable start/reconcile logic: Docker, container, tunnel, catalog, DNS wait. |
| `lib/stop.ps1` | Stops catalog/tunnel/container; never removes volumes/containers permanently. |
| `lib/start-local-catalog.ps1` | Detects LAN IP, adds firewall rule, launches hidden catalog server. |
| `lib/local-catalog-server.ps1` | Tiny HTTP server for catalog page + QR + JSON. |
| `lib/qrcode.min.js` | Offline QR code generator library (client-side). |
| `lib/wait-tunnel.ps1` | Waits for public DNS (DoH) and verifies the tunnel end-to-end. |
| `lib/build-hexfix-image.ps1` | Builds `anisette-server-rs:hexfix` from PR #33 source. |
| `fix-20970/README.md` | Optional patched SideStore IPA + iloader instructions and checksums. |
| `fix-20970/download-fix.ps1` | Downloads and SHA-256 verifies the IPA and iloader. |
| `fix-20970/SideSign-config-503.json` | Fallback SideSign raw JSON config only for `503`. |
| `anisette-servers.json` | Generated runtime catalog; ignored by Git. |
| `state/`, `bin/` | Runtime state/logs and downloaded `cloudflared.exe`; ignored by Git. |

Ignored/generated files are intentionally not committed: `state/`, `bin/`,
`anisette-servers.json`, the 30 MB IPA and iloader executable. Run
`fix-20970/download-fix.ps1` or `start-anisette.bat` to fetch them.

## Troubleshooting

| Symptom / error | Cause and fix |
| --- | --- |
| `InvalidIdentifier` during V3 provisioning | Using upstream image without PR #33 hex fix. Ensure `ANISETTE_IMAGE=anisette-server-rs:hexfix`; rebuild with `lib/build-hexfix-image.ps1` or `start-anisette.bat` if image missing. |
| `-20970` "account information was entered incorrectly" | Client-side GrandSlam headers missing in official SideStore 0.7.0-alpha. Install `fix-20970/SideStore-login-fix.ipa` with iloader 2.4.8+ (same Apple ID, install over existing app; do not uninstall). |
| `-80046` "This action cannot be completed at this time" after password/2FA | Server not using macOS profile, or stale client overrides. Ensure `ANISETTE_BACKEND=macos`, then in SideStore: Remote Server Sync -> Fetch -> Save as Overrides -> Reset `adi.pb` (Keep header customizations checked) -> force-close -> sign in. |
| `-80045` | Anisette profile mismatch/rejected. Use `macos` backend and re-fetch overrides; do not use stale Windows/Android client info. |
| `-29004` environment mismatch | Use `ANISETTE_SERIAL_NUMBER=C02000000000` (default) and the patched SideStore build (retries with fresh identity). Reset `adi.pb` and retry without spamming sign-in. |
| `503 / bad response from the server` | Use the patched SideStore build; if it persists, SideStore -> Settings -> User Customizations -> SideSign Config -> Raw JSON: paste `fix-20970/SideSign-config-503.json`, Save Raw JSON, Reset `adi.pb` with Keep headers, retry. |
| `401` / `-45063` / session drops | Verify **On-Device Anisette = OFF**, **Auto Rotation = OFF**, Fetch + Save as Overrides, Reset `adi.pb` with Keep headers, force-close/reopen. |
| 2FA SMS fails / HTTP 403 | Use the 6-digit code or approval from a **trusted device**, not SMS. |
| `UDID` / pairing / device errors | Connect the iPhone via USB, unlock, Trust This Computer; in iloader use **Manage Pairing File -> SideStore -> Place**. Keep **LocalDevVPN** ON and Wi-Fi active during sign-in. |
| Sign-in fails right after starting the script | Cloudflare DNS for the new Quick Tunnel is still propagating. Wait for `ANISETTE V3 READY - TUNNEL VERIFIED` (or rerun `start-anisette.bat` to resume waiting). |
| Catalog page / QR does not open on iPhone | IP changed (DHCP/hotspot) or hotspot isolates clients. Rerun `start-anisette.bat` and use the new URL; or set `ANISETTE_LAN_IP`; or transfer `anisette-servers.json` manually to the iPhone Files. |
| Port 6969 already in use | Stop the other process or set another `ANISETTE_PORT` (for example `6970`) and rerun. |
| Docker not responding | Start Docker Desktop; enable WSL 2 engine; ensure Linux containers; check virtualization in BIOS/Windows features. |
| cloudflared download fails | Download `cloudflared-windows-amd64.exe` (or arm64) from Cloudflare GitHub releases and save as `bin\cloudflared.exe`. |
| Image build fails | Check internet access and Docker Desktop resources; rerun `start-anisette.bat` (Docker build cache is reused). |

Logs and state: `state/cloudflared.log`, `state/catalog-server.log`,
`state/catalog-launcher.log`, `state/tunnel-url.txt`, `state/catalog-url.txt`.
The catalog JSON is `anisette-servers.json` in the repository root.

Useful verification commands while running:

```powershell
curl.exe http://127.0.0.1:6969/v3/client_info
curl.exe http://127.0.0.1:6969/
docker ps --filter "name=anisette-v3"
docker volume ls
```

Expected `client_info` with the default backend:
`<MacBookPro16,2> <Mac OS X;26.7.1;25G241> <com.apple.AuthKit/1 (com.apple.akd/1.0)>`.

## Security and privacy

- Anisette container port is published only on `127.0.0.1:6969`; the only
  remote exposure is the random temporary `https://*.trycloudflare.com`
  endpoint used by SideStore.
- The local catalog server binds to `0.0.0.0` on a LAN port so the iPhone can
  download the JSON; the Windows Firewall rule allows TCP 80/8080/8088/8888
  only from `LocalSubnet`.
- These scripts do not store Apple ID credentials or passwords. SideStore keeps
  account data on the iPhone. Logs may contain the temporary tunnel URL.
- Do not commit `state/`, `anisette-servers.json`, downloaded binaries or
  personal screenshots. A `.gitignore` is included.
- The patched SideStore build and iloader are community/third-party software.
  Use a secondary Apple ID for testing where possible.

## Credits and references

- Upstream Anisette server: <https://github.com/fdkevin0/anisette-server-rs>
- Hex identifier PR #33: <https://github.com/fdkevin0/anisette-server-rs/pull/33>
- SideStore: <https://github.com/SideStore/SideStore>
- SideStore error reference: <https://docs.sidestore.io/docs/troubleshooting/error-codes>
- SideSign PR #14: <https://github.com/SideStore/SideSign/pull/14>
- Patched SideStore build source: <https://github.com/GordonFreem3n/sidestore-login-fix>
- iloader: <https://github.com/nab138/iloader>
- Cloudflare cloudflared: <https://github.com/cloudflare/cloudflared>
- QR library: `lib/qrcode.min.js` (David Shim / qrcodejs contributors, MIT)

## License

MIT License. See `LICENSE`. Third-party components and unofficial builds keep
their own licenses and are provided without warranty.
