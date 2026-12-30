# rex-wine for Fedora

Run the **Rex for Windows** client (`rexapp.exe`) on Fedora with Fedora's own
Wine, connected to the native Linux Rex server on the same machine. There's no
Linux GUI client for [Rex](https://www.superlogical.com/rex) yet, but the
Windows one works well under Wine.

This is a Fedora (RPM, no Nix) take on
[b0o/rex-wine-flake](https://github.com/b0o/rex-wine-flake), with fixes for
what Fedora's Wine packaging lacks. It is unofficial and not affiliated with
Superlogical. **Rex itself is not included**: you need your own copy of
`rexapp.exe`.

## Requirements

- Fedora 45 or newer, x86_64, Wayland or X11 desktop
- The native Linux Rex server, installed and running (`rex server status`)
- A GPU with Vulkan (`vulkaninfo --summary`), for DXVK
- `rexapp.exe` from Rex for Windows (see below)

## Install

From COPR:

```sh
sudo dnf copr enable devlead/rex-wine
sudo dnf install rex-wine
```

Or build the RPM yourself:

```sh
sudo dnf install git make rpm-build 'dnf-command(builddep)'
git clone https://github.com/devlead/rex-wine-fedora && cd rex-wine-fedora
sudo dnf builddep rex-wine.spec
make rpm
sudo dnf install build/rpmbuild/RPMS/x86_64/rex-wine-*.rpm
```

The RPM pulls in Fedora's `wine-core` (11.23 or later), DXVK, and the fonts Rex
needs under Wine.

## Get `rexapp.exe`

Rex for Windows is a single exe; no installer is needed. Either download it from
your Rex account's installation page, or copy it from a Windows PC that runs
Rex. If that PC can reach this machine's Rex server (for example over
Tailscale), Rex can push the file itself. In PowerShell on the Windows PC:

```powershell
$rex = "$env:LOCALAPPDATA\Superlogical\Rex\bin\rex.exe"
& $rex -S https://<your-linux-rex-server>.ts.net cp (Get-Process rexapp).Path :rexapp.exe
```

Then, on Fedora:

```sh
rex-wine install-app ~/rexapp.exe
rex-wine
```

`install-app` also installs the app's icons for the **Rex (Windows)** menu
entry. Rex doesn't update itself under rex-wine; to update, copy the new exe and
run `install-app` again.

## Bring over settings and saved hosts from Windows (optional)

Settings live in `config.ini`. Saved remote hosts live on the server the client
uses as "local", so on Windows they're in the bundled Windows server. Export
both on the Windows PC:

```powershell
$rex = "$env:LOCALAPPDATA\Superlogical\Rex\bin\rex.exe"
$srv = "https://<your-linux-rex-server>.ts.net"
& $rex -S $srv cp "$env:LOCALAPPDATA\Superlogical\Rex\config.ini" :
& $rex api call hosts.list | Set-Content -Encoding utf8 "$env:TEMP\rex-hosts.json"
& $rex -S $srv cp "$env:TEMP\rex-hosts.json" :
```

Then on Fedora:

```sh
rex-wine import-config ~/config.ini        # backs up the current config first
rex-wine import-hosts --dry-run ~/rex-hosts.json
rex-wine import-hosts ~/rex-hosts.json
```

`import-config` drops the Windows server's `[server] tailscale_*` settings and
sets fonts that exist on Fedora. It also warns about fonts named in the config
that aren't installed. Without them, Rex draws no text. `import-hosts` skips the
entry for this machine's own server and any hosts declared in the other
server's config files.

## How it works

```
rexapp.exe ──\\.\pipe\rex-<SID>──▶ rex-bridge.exe ──AF_UNIX──▶ /run/user/<uid>/rex/server.sock
   (Wine)                             (Wine)                    (native Linux rex server)
```

Rex for Windows normally talks to its bundled Windows server over a named
pipe. `rex-bridge.exe` serves that pipe and relays the bytes to the Linux
server's Unix socket, which Wine's Winsock can reach. Sessions, shells and
`init.lua` all stay on the Linux server. The launcher (`rex-wine`) keeps a Wine
prefix in `~/.local/share/rex-wine`, starts the bridge, then the app, and stops
the bridge when the last window closes.

What Fedora needed beyond the upstream flake:

| Problem | Fix |
|---|---|
| Fedora's Wine has no `icu.dll`; Rex imports two time-zone functions from it and exits with code 53 | `icu.dll` stand-in (`src/icu.c`); the zone comes from `TZ`, set from `timedatectl` |
| Fedora's DXVK is a Wine *builtin* chosen through `alternatives`; linked in as native it doesn't load | `WINEDLLOVERRIDES=d3d11,dxgi=b` |
| Rex's `fallback_fonts` default (Segoe UI Emoji/Symbol) doesn't exist; symbols such as ⏵ draw as boxes | `fallback_fonts = Noto Sans Symbols 2, Noto Emoji, Symbola` (packaged deps) |
| Rex checks that the shell's program exists on the Windows side | `system32\bash.exe` links to `/usr/bin/bash` |
| Segoe UI (the UI font) isn't free | Wine font replacement → Inter Variable |

From upstream, unchanged: the bridge, and the `normaliz.dll` proxy, which hides
the maximized state so Rex doesn't lay itself out under the panel. Both are
vendored in `src/`; see [THIRD_PARTY.md](THIRD_PARTY.md).

## Usage

```
rex-wine [APP ARGS...]                  start Rex
rex-wine install-app FILE               install or update rexapp.exe
rex-wine import-config FILE             merge a Windows config.ini
rex-wine import-hosts [--dry-run] FILE  import a Windows hosts.list export
rex-wine --stop                         stop Wine in the prefix
rex-wine --wine ARGS...                 run wine in the prefix (e.g. winecfg)
```

| Variable | Effect |
|---|---|
| `REX_WINE_DRIVER=auto\|wayland\|x11` | Wine display driver (auto prefers Wayland) |
| `REX_WINE_SCALE=1.25` | UI scale (Wine DPI), for HiDPI screens |
| `REX_WINE_SOCKET=PATH` | Rex server socket (default `$XDG_RUNTIME_DIR/rex/server.sock`) |
| `REX_WINE_HIDE_MAXIMIZED=0` | Don't use the `normaliz.dll` proxy |
| `REX_WINE_SHELL=zsh` | Shell for new terminals (default `bash`) |

Rex's tray, auto-updater and Windows shells (cmd, PowerShell, WSL) are turned
off on every start. Everything else is yours to change in Rex's Settings.

## Troubleshooting

- **Logs:** `~/.local/share/rex-wine/bridge.log` and `wineboot.log`. The app's
  own log is `…/prefix/drive_c/users/$USER/AppData/Local/Superlogical/Rex/data/log.txt`.
  Run `WINEDEBUG=err+all rex-wine` for Wine's errors.
- **No window or a stuck start:** `rex-wine --stop`, then start again.
- **Black window or crash:** check `vulkaninfo --summary`. To try Wine's
  OpenGL renderer instead of DXVK, switch Fedora's alternatives:
  `sudo alternatives --config 'wine-d3d11(x86-64)'` (and the same for `wine-dxgi(x86-64)`).
- **A symbol or emoji is a box:** find a font that has it with
  `fc-list ':charset=23f5' family`, and add it to `fallback_fonts` in Rex's
  `config.ini`.
- **No text at all:** a font named in `config.ini` isn't installed. See the
  `import-config` warnings, or check `font_family` and `ui_font_family`.
- **Too small on HiDPI:** `REX_WINE_SCALE=1.5 rex-wine`.
- **Keyboard problems on Wayland:** try `REX_WINE_DRIVER=x11 rex-wine`.
- **Start over:** `rex-wine --stop && rm -rf ~/.local/share/rex-wine/prefix`.
  This also resets Rex's settings, which live inside the prefix.

## Tested with

Fedora 45 KDE Plasma (Wayland), wine-staging 11.23, DXVK 2.7.1, Intel UHD
620, Rex for Windows 0.1.1-preview.63, rex server 1.0.1. Swedish keyboard,
AltGr symbols and å/ä/ö work on the Wayland driver.

## License

MIT; see [LICENSE](LICENSE). `src/bridge.c` and `src/unmaximize.c` are from
b0o/rex-wine-flake (MIT). Rex is proprietary software by Superlogical, Inc.
and is not distributed here.
