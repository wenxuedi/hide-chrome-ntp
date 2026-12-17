# hide-chrome-ntp

Hides the Google logo and the search box on Chrome's own New Tab page. Your
background image, shortcuts and the Gmail/Images links stay as they are, and you
can still search from the address bar.

Extensions cannot do this: since Chrome 150, extensions can't run on `chrome://`
pages even with the `extensions-on-chrome-urls` flag. These scripts instead patch
the New Tab page template inside the browser's `resources.pak`. They add
`style="display:none !important"` to the logo and the search box and change
nothing else.

| Script | Browser | File patched |
|---|---|---|
| `hide-chrome-ntp-logo-search-linux.sh` | Google Chrome; Chromium from `dnf` (Fedora) | `/opt/google/chrome/resources.pak`, `/usr/lib64/chromium-browser/resources.pak` |
| `hide-chrome-ntp-logo-search-macos.sh` | Google Chrome | `Google Chrome.app/.../Versions/Current/Resources/resources.pak` |
| `hide-chrome-ntp-logo-search-windows.ps1` | Google Chrome | `...\Google\Chrome\Application\<version>\resources.pak` |

## Usage

Quit the browser completely first; the scripts refuse to run while it is open.

**Linux**

```bash
sudo bash hide-chrome-ntp-logo-search-linux.sh            # patch
sudo bash hide-chrome-ntp-logo-search-linux.sh --restore  # undo
```

**macOS**

```bash
bash hide-chrome-ntp-logo-search-macos.sh            # patch
bash hide-chrome-ntp-logo-search-macos.sh --restore  # undo
```

**Windows** (PowerShell, run as Administrator)

```powershell
powershell -ExecutionPolicy Bypass -File .\hide-chrome-ntp-logo-search-windows.ps1            # patch
powershell -ExecutionPolicy Bypass -File .\hide-chrome-ntp-logo-search-windows.ps1 -Restore   # undo
```

## Behaviour

- **Backups.** Before the first patch, each script saves the original file:
  - Linux: `resources.pak.orig-<version>`, next to the original.
  - Windows: `resources.pak.orig`, next to the original.
  - macOS: `chrome-ntp-backup/` next to the script, outside `Chrome.app`.

  `--restore` / `-Restore` copies the backup back.
- **Safe to re-run.** A second run reports "Already patched" and changes nothing.
- **Unrecognised layouts.** If the New Tab page layout isn't recognised, the
  script stops with "template not found" and changes nothing.
- **Browser updates.** An update replaces `resources.pak`, so run the script
  again after each update.

## Limitations

- **Flatpak and Snap.** Chromium installed with Flatpak or Snap cannot be patched;
  its files are read-only.
- **Search engine.** The browser must use Google as its default search engine;
  with other engines it shows a simpler New Tab page without the Google logo.
- **macOS code signature.** Patching breaks the code signature of
  `Google Chrome.app`. Chrome normally still starts, but if it reports it is
  damaged or keeps asking for the Keychain password, restore.
  - If you get "Operation not permitted", allow Terminal under *System Settings >
    Privacy & Security > App Management*.
- **Testing.** The Windows script has not been tested on a Windows machine.
  - The macOS script's patching logic was tested on a Linux `resources.pak`
    (same format), not on a Mac.
- **Older versions.** The macOS and Windows scripts only know the current
  search box layout (`searchboxContainer`). The Linux script also accepts
  older ones (`realboxContainer`, `ntp-realbox`).
