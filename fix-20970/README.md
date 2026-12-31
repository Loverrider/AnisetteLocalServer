# SideStore sign-in fix (unofficial build)

This folder documents the optional client-side fix needed by SideStore 0.7.0-alpha
to complete Apple ID sign-in (`-20970`). The local Anisette server itself works
without this folder, but the official SideStore 0.7.0-alpha as of December 2026
still fails sign-in with `-20970` because its GrandSlam requests omit the app
identity headers.

## Files

| File | Description |
| --- | --- |
| `SideStore-login-fix.ipa` | Patched SideStore 0.7.0 IPA. Not committed to Git; run `download-fix.ps1` or download it manually. |
| `iloader-windows-x64.exe` | Official iloader 2.4.8 portable executable for signing/installing the IPA on Windows. Not committed to Git. |
| `SideSign-config-503.json` | Fallback SideSign configuration to use only if sign-in shows `503 / bad response from the server`. |
| `SHA256SUMS.txt` | Expected SHA-256 checksums for the IPA and iloader executable. |
| `download-fix.ps1` | Downloads both files into this folder and verifies their SHA-256 hashes. |

## Download and verify

From PowerShell in the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-20970\download-fix.ps1
```

Or download manually:

- IPA: `https://github.com/GordonFreem3n/sidestore-login-fix/releases/download/v1.2-fix/SideStore.ipa`
  -> save as `SideStore-login-fix.ipa`
  - SHA-256: `d87c63973ac99b27f29fc7d79962f10c5af3bb752dee37e496633e59bf5a673c`
- iloader 2.4.8: `https://github.com/nab138/iloader/releases/download/v2.4.8/iloader-windows-x64.exe`
  -> save as `iloader-windows-x64.exe`
  - SHA-256: `86ecaf74112a3bc210c49b129a01978edc20e93dc00f2e28081bc8cc3346ecb6`

## What the patched build contains

Source release: `GordonFreem3n/sidestore-login-fix` `v1.2-fix` (built from
official SideStore commit `a6cb0e7b5cbe8ab5feef2a357dc9a6bdd6ad5aa0`):

- SideSign PR #14 / `-20970` fix: Xcode app identity headers on GrandSlam
  requests (`capp=Xcode`, `X-Apple-Client-App-Name: Xcode`,
  `X-Apple-I-Client-Bundle-Id: com.apple.dt.Xcode`, `X-Apple-App-Info`,
  `X-Xcode-Version`) and fallback serial `C02000000000`.
- Client Info normalization from `<macOS;...>` to `<Mac OS X;...>` to avoid
  HTTP 503 responses.
- Automatic retry with a fresh identity on `-29004` (up to 6 attempts).

The file is verified locally:

- `CFBundleIdentifier=com.SideStore.SideStore`, version `0.7.0` (build `0700`),
  minimum iOS `15.0`.
- Binary contains the patch markers `X-Apple-Client-App-Name`,
  `X-Apple-I-Client-Bundle-Id`, `com.apple.dt.Xcode`, `C02000000000`.

## Installation

> This is an unsigned, **unofficial** community build. It is not supported by
> the SideStore team. For testing, a secondary/dedicated Apple ID is recommended.

1. Run `download-fix.ps1` and check that both SHA-256 hashes match.
2. Connect the iPhone to the PC with a USB data cable, unlock it and tap
   **Trust This Computer**. On Windows, install iTunes or the Microsoft Store
   **Apple Devices** app if iloader cannot see the device.
3. Run `iloader-windows-x64.exe`.
4. Select the iPhone at the top.
5. Sign in with **the same Apple ID used by the existing SideStore/Spotify**.
   Complete 2FA with a code from a trusted device.
6. Open **Import IPA**, select `SideStore-login-fix.ipa`, and install it over the
   existing SideStore. The bundle ID is the same, so iOS updates it in place:
   SideStore data, pairing files and already installed apps (including Spotify)
   are preserved. **Do not uninstall SideStore or Spotify.**
7. If iloader offers **Manage Pairing File**, select **SideStore** and click
   **Place** to refresh the pairing files for this PC.
8. If iloader asks to revoke certificates or to uninstall an app, stop and do
   not confirm. Take note of the exact message.
9. Continue with the SideStore setup in the root `README.md` (import the fresh
   `anisette-servers.json`, select the local server, Auto Rotation OFF,
   On-Device Anisette OFF, Remote Server Sync Fetch -> Save as Overrides,
   Reset adi.pb with Keep header customizations checked).

## If `503 / bad response from the server` appears

In SideStore: **Settings -> User Customizations -> SideSign Config -> Raw JSON**.
Paste the full content of `SideSign-config-503.json`, tap **Save Raw JSON**, then
run **Reset adi.pb** with **Keep header customizations** checked and retry.

## If `-80046` appears

That error is server-side Anisette profile related. Use the default `macos`
backend of the local Anisette server (see the root `README.md`), then in
SideStore run **Remote Server Sync -> Fetch -> Save as Overrides**, reset
`adi.pb`, force-close and sign in again.

## Limitations

- Real Apple ID sign-in cannot be tested without an iPhone and Apple ID.
- Apple changes its private authentication rules periodically; if a new error
  code appears, update the server/client fixes accordingly.
