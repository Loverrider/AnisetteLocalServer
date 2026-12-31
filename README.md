# Anisette Local Server for SideStore (Windows)

Self-hosted Anisette v3 server for SideStore on Windows, with a free Cloudflare
HTTPS tunnel. It runs on your PC with Docker Desktop. No cloud account, no Mac
and no paid service are required.

The scripts work from any folder, on any Windows PC: paths are relative, Docker
and `cloudflared` are detected automatically, and the Docker volume with the
Anisette identity is preserved between runs.

---

## Requirements

- Windows 10 (1803+) or Windows 11
- Docker Desktop with **Linux containers** (WSL 2 backend)
- Internet connection
- iPhone with SideStore
- USB cable for the one-time SideStore installation
- `curl.exe` and Windows PowerShell 5.1 (already included in Windows 10/11)

---

# Setup on a new PC

## 1. Install Docker Desktop

1. Install Docker Desktop from <https://www.docker.com/products/docker-desktop/>.
2. Start Docker Desktop and wait until it says **Engine running**.
3. Open Docker Desktop -> **Settings -> General**:
   - enable **Use the WSL 2 based engine**;
   - make sure it is using **Linux containers**.
4. Leave Docker Desktop running.

## 2. Download this project

Download or clone this repository to any folder. Spaces in the path are fine.

The first start will download/build what is missing automatically:

- Docker image `anisette-server-rs:hexfix` (built once, can take several minutes);
- `cloudflared.exe` in `bin/`;
- `anisette-servers.json`.

## 3. Install patched SideStore on the iPhone (one time only)

The official SideStore 0.7.0-alpha fails sign-in with `-20970`. Install the
patched build before configuring Anisette. It has the same bundle ID, so it
installs **over** your existing SideStore and does not remove Spotify or your
installed apps.

1. Open PowerShell in the project folder and run:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-20970\download-fix.ps1
   ```

   This downloads `fix-20970\SideStore-login-fix.ipa` and
   `fix-20970\iloader-windows-x64.exe` and verifies their SHA-256 hashes.

2. Connect the iPhone to the PC with a USB data cable, unlock it and tap
   **Trust This Computer**.

3. Run `fix-20970\iloader-windows-x64.exe`. If Windows SmartScreen warns that
   the app is unsigned, click **More info -> Run anyway** (the SHA-256 was
   verified in step 1).

4. Select your iPhone at the top.

5. Sign in with **the same Apple ID used by your existing SideStore/Spotify**.
   Complete 2FA with the code shown on your trusted device.

6. Open **Import IPA**, select `fix-20970\SideStore-login-fix.ipa` and install it
   over the existing SideStore.

   - If iloader asks to overwrite/update SideStore: confirm.
   - **Do not uninstall SideStore or Spotify.**
   - If iloader asks to revoke certificates or to remove an app: **stop and do
     not confirm**.

7. Open **Manage Pairing File**, select **SideStore** and click **Place**.

Keep the iPhone connected or nearby until installation finishes.

## 4. Start the server (do this every time you need SideStore)

1. Double-click:

   ```text
   start-anisette.bat
   ```

2. Wait for this message:

   ```text
   ANISETTE V3 READY - TUNNEL VERIFIED
   ```

   The first run on a new PC may take several minutes while Docker builds the
   local image. Later runs are faster.

3. The script opens the catalog page on the PC and copies the short iPhone URL
   to the clipboard. Example: `http://192.168.1.50`.

4. Keep the PC awake and Docker Desktop running while SideStore needs to sign
   in or refresh apps.

> **Cloudflare DNS delay:** a new tunnel can take 5-25 minutes to appear in DNS.
> If you see `TUNNEL CREATED - CLOUDFLARE DNS STILL PENDING`, the tunnel is still
> active. Wait a few minutes, then run `start-anisette.bat` again to resume
> waiting on the same URL. Do not run `stop-anisette.bat` while waiting.

## 5. Configure SideStore on the iPhone (first time)

The iPhone and PC must be on the same Wi-Fi/LAN to use the QR code/short URL.

1. Open the short URL in **Safari** on the iPhone, or scan the QR code on the
   catalog page on the PC.
2. Tap **Download anisette-servers.json** and save it to **Files**.
3. Open SideStore -> **Settings -> Anisette Servers**.
4. Tap **+**, choose `anisette-servers.json` from **Files**, tap **Import**.
5. Select the imported server **Anisette Locale**.
6. Turn **Enable Auto Rotation** OFF.
7. Go back to **Settings -> User Customizations**:
   - **On-Device Anisette**: OFF;
   - **Anisette Client Configuration -> Remote Server Sync**: tap **Fetch**,
     then **Save as Overrides**;
   - **Reset adi.pb**: enable **Keep header customizations** and confirm.
8. Force-close SideStore and reopen it.
9. Turn **LocalDevVPN** ON and keep Wi-Fi/cellular active.
10. Tap **Sign in with Apple ID**, enter email/password and the 2FA code from
    your trusted device (not SMS).
11. Choose your team, then go to **My Apps -> Refresh** on Spotify or any app.

### If the QR code or local page does not open on the iPhone

Some iPhone Personal Hotspots block the phone from reaching the PC.

- Rerun `start-anisette.bat` after connecting to the hotspot so the IP updates;
- or copy `anisette-servers.json` to the iPhone another way (Files, email,
  cloud, AirDrop) and import it from **Files**;
- or set a specific address before starting:

  ```powershell
  $env:ANISETTE_LAN_IP = "192.168.1.50"
  .\start-anisette.bat
  ```

## 6. Every time the PC restarts or you see a new tunnel URL

The tunnel URL changes after `stop-anisette.bat` or a PC restart.

1. Run `start-anisette.bat` and wait for `ANISETTE V3 READY - TUNNEL VERIFIED`.
2. Open the new short URL on the iPhone and download the new
   `anisette-servers.json`.
3. SideStore -> **Settings -> Anisette Servers** -> `+` -> import the new JSON.
4. Select **Anisette Locale** and turn **Enable Auto Rotation** OFF.
5. **User Customizations -> Remote Server Sync -> Fetch -> Save as Overrides**.
6. Force-close and reopen SideStore.
7. Try **My Apps -> Refresh** with the PC still running.

If SideStore asks you to sign in again or shows a session error: **Reset adi.pb**
with **Keep header customizations** checked, force-close, reopen and sign in
again. Apps already signed keep working until their 7-day signature expires;
the PC must be running to refresh them.

## 7. Stop the server

Double-click:

```text
stop-anisette.bat
```

This stops the local catalog server, the Cloudflare tunnel and the Docker
container. It never deletes the Docker volume or your ADI identity. The tunnel
URL will change at the next start.

---

# Troubleshooting

| Problem | Solution |
| --- | --- |
| `InvalidIdentifier` | Make sure you use the default image `anisette-server-rs:hexfix`. Delete nothing; run `start-anisette.bat` again to rebuild/use it. |
| `-20970` "account information was entered incorrectly" | Install the patched SideStore from step 3 (`fix-20970\SideStore-login-fix.ipa`). The official SideStore 0.7.0-alpha still has this bug. |
| `-80046` after password/2FA | The server must use the default `ANISETTE_BACKEND=macos` (do not set `windows`). In SideStore: Fetch -> Save as Overrides -> Reset `adi.pb` with Keep headers -> force-close -> sign in again. |
| `-80045` | Use backend `macos` and refresh the SideStore overrides (Fetch -> Save as Overrides). |
| `-29004` environment mismatch | Use the default serial (`C02000000000`, already set by the script), Reset `adi.pb` with Keep headers, and retry with the patched SideStore. |
| `503 / bad response from the server` | In SideStore: Settings -> User Customizations -> SideSign Config -> Raw JSON. Paste `fix-20970\SideSign-config-503.json`, Save Raw JSON, Reset `adi.pb` with Keep headers, retry. |
| `401` / `-45063` | Check On-Device Anisette OFF, Auto Rotation OFF, Fetch + Save as Overrides, Reset `adi.pb` with Keep headers. |
| 2FA SMS error / HTTP 403 | Use the code or approval from a trusted Apple device, not SMS. |
| `UDID` / pairing / device error | Connect the iPhone by USB, unlock and Trust the PC. In iloader: Manage Pairing File -> SideStore -> Place. Keep LocalDevVPN ON and Wi-Fi active. |
| Tunnel stays "DNS STILL PENDING" | Wait 5-25 minutes and run `start-anisette.bat` again to resume waiting. Do not stop the tunnel. |
| QR/local page does not open | See "If the QR code or local page does not open" above. |
| Port 6969 already in use | Stop the other program or start with another port: `set ANISETTE_PORT=6970` then `start-anisette.bat`. |
| Docker is not responding | Open Docker Desktop, enable WSL 2 / Linux containers, wait for Engine running, then retry. |
| Docker image build fails | Check internet access and Docker Desktop disk/CPU; run `start-anisette.bat` again (Docker build cache is reused). |
| cloudflared download fails | Download `cloudflared-windows-amd64.exe` from Cloudflare releases and save it as `bin\cloudflared.exe`. |

Logs are in `state\` (`cloudflared.log`, `catalog-server.log`,
`catalog-launcher.log`). The current tunnel URL is in `state\tunnel-url.txt`.

Quick checks while the server is running:

```powershell
curl.exe http://127.0.0.1:6969/v3/client_info
curl.exe http://127.0.0.1:6969/
docker ps --filter "name=anisette-v3"
```

The expected profile with the default backend is:
`<MacBookPro16,2> <Mac OS X;26.7.1;25G241> <com.apple.AuthKit/1 (com.apple.akd/1.0)>`.

---

# Optional settings

Set these environment variables before running `start-anisette.bat` only if
needed. Defaults work on most PCs.

| Variable | Default | Description |
| --- | --- | --- |
| `ANISETTE_BACKEND` | `macos` | Keep `macos` for SideStore 0.7.0 sign-in. Other values: `windows`, `android`. |
| `ANISETTE_PORT` | `6969` | Local port for the Anisette server. |
| `ANISETTE_CONTAINER` | `anisette-v3` | Docker container name. |
| `ANISETTE_IMAGE` | `anisette-server-rs:hexfix` | Docker image name. |
| `ANISETTE_VOLUME` | auto | Docker volume with ADI data. Auto-detects existing/legacy volume; default new installs use `anisette-data`. |
| `ANISETTE_SERIAL_NUMBER` | `C02000000000` | Serial used for new V3 identities. |
| `ANISETTE_SERVER_NAME` | `Anisette Locale` | Name shown in SideStore after importing the JSON. |
| `ANISETTE_TUNNEL_PROTOCOL` | `http2` | cloudflared protocol (`http2`, `quic`, or `none`). |
| `ANISETTE_DNS_WAIT_MIN` | `30` | Minutes to wait for Cloudflare DNS publication. |
| `ANISETTE_LAN_IP` | auto | Force the LAN IP used by the local catalog/QR page. |
| `ANISETTE_DOCKER_EXE` | auto | Path to `docker.exe`. |
| `ANISETTE_DOCKER_DESKTOP_EXE` | auto | Path to `Docker Desktop.exe`; `none` disables auto-start. |
| `CLOUDFLARED_EXE` | auto | Path to `cloudflared.exe`. |
| `ANISETTE_NO_BROWSER=1` | off | Do not open the catalog page automatically. |
| `ANISETTE_NO_UAC=1` | off | Do not create the firewall rule via UAC. |
| `ANISETTE_NO_PAUSE=1` | off | Do not pause at the end (automation). |

Example:

```powershell
$env:ANISETTE_PORT = "6970"
$env:ANISETTE_NO_BROWSER = "1"
.\start-anisette.bat
```

---

# Files and security

| Path | Description |
| --- | --- |
| `start-anisette.bat` / `stop-anisette.bat` | Double-click launchers. |
| `lib\start.ps1`, `lib\stop.ps1`, `lib\common.ps1` | Main logic and shared helpers. |
| `lib\start-local-catalog.ps1`, `lib\local-catalog-server.ps1` | Optional LAN catalog page, QR code and JSON download. |
| `lib\wait-tunnel.ps1` | Waits for tunnel DNS and verifies the public URL. |
| `lib\build-hexfix-image.ps1` | Builds `anisette-server-rs:hexfix` from the patched source. |
| `fix-20970\README.md` | Details about the optional patched SideStore IPA + iloader. |
| `state\`, `bin\`, `anisette-servers.json` | Generated files, not committed to Git. |

- The Docker container listens only on `127.0.0.1:6969`. Only the temporary
  `https://*.trycloudflare.com` tunnel is reachable from the internet.
- The local catalog server is reachable only on the local network; Windows
  Firewall allows it only from `LocalSubnet`.
- Scripts never store your Apple ID password and never run `docker rm -v`,
  `docker volume rm` or `docker system prune`. The Docker volume with the ADI
  identity is always preserved.
- The patched SideStore build and iloader are unofficial community tools. Use
  a secondary Apple ID for testing if possible.

## Credits

- <https://github.com/fdkevin0/anisette-server-rs> and PR #33 (hex identifier)
- <https://github.com/SideStore/SideStore>
- <https://github.com/GordonFreem3n/sidestore-login-fix> (patched SideStore)
- <https://github.com/nab138/iloader>
- <https://github.com/cloudflare/cloudflared>
- QR library: `lib/qrcode.min.js` (MIT)

## License

MIT License. See `LICENSE`.
