# Darkflame Universe Launcher

Launcher for running LEGO Universe locally using [DarkflameServer](https://github.com/DarkflameUniverse/DarkflameServer). Handles server installation, player accounts and starting the game. Requires a copy of the LEGO Universe client.

<img src="assets/screenshot.png" />

## Getting started

1. Download the executable from [Releases](https://github.com/Senecovian/DarkflameUniverseLauncher/releases).
2. Run `DarkflameUniverseLauncher.exe` and select the game folder containing `legouniverse.exe` and `res`. The folder must be writable.
3. Click Play. On first run, the launcher downloads [DarkflameServer v3.4.0](https://github.com/DarkflameUniverse/DarkflameServer/releases/tag/v3.4.0), checks its SHA-256 checksum and installs it under `DarkflameSolo` in the game folder.
4. Create an account when prompted and use it to log into the game.

Keep the launcher open while playing. By default the server stops when the game closes. Wait for it to finish saving before shutting down.

## Players

The Play tab lists local accounts and their characters. Select an account and click Play. After the first run, the launcher automatically fills in the username on the login screen.

You can add accounts, change passwords, toggle administrator commands and delete accounts from this tab. Deleting an account also deletes its characters. A backup is made beforehand.

## Backups

Back up your game folder before using the launcher. Existing server databases are not imported.

To make a manual backup, close the game and server and click Back up now in the Saves tab. Backups are stored in dated folders under `SoloBackups` and contain account data.

Automatic backups are made before each session. The last 10 are kept. This can be disabled in the Saves tab.

To restore a backup, select it and click Restore selected. The current saves are backed up before restoring.

The launcher temporarily modifies `boot.cfg` to connect to the local server. The original is stored as `boot.cfg.solo-backup`. If the launcher exits unexpectedly, stop the game and server and use Restore boot.cfg in Settings.

## Troubleshooting

- Server fails to start: check Server logs in the Help tab and make sure UDP port 1001 is free.
- Server already running: the launcher offers to stop the old process when clicking Play (Windows only).
- Game closes on startup: check Game logs in the Help tab.
- Server hangs during shutdown: use Force stop after a minute.
- Stuck at 55%: try lowering the MTU in Settings (default 1228).
- Use network version 171022 unless your client requires 171023.

## Updates

Use Check for updates or download the latest version from [Releases](https://github.com/Senecovian/DarkflameUniverseLauncher/releases).

Close the launcher before replacing the executable. Server files and saves are unaffected.

## Building

Requires Lazarus trunk, Free Pascal, LCL and the `LazDarkRuntime` and `LazDarkDsgn` packages.

Open [src/DarkflameUniverseLauncher.lpi](src/DarkflameUniverseLauncher.lpi) and select the Release build mode, or run:

```sh
lazbuild --build-mode=Release src/DarkflameUniverseLauncher.lpi
```

Linux and macOS builds are experimental.

- Both require Wine, curl, unzip, chmod and the system SQLite library.
- Linux requires `sha256sum` and `script` from util-linux.
- macOS requires `shasum` and may require manual approval of the server binaries.

To publish a release, update `LauncherVersion` in `src/LauncherUpdates.pas`, build and create a GitHub release with the matching version tag (e.g. `1.0.1`, without the `v` prefix).

## License

Copyright (c) 2026 Senecovian. [MIT License](LICENSE).

Not affiliated with the LEGO Group or the Darkflame Universe team. The game client and server are distributed separately.