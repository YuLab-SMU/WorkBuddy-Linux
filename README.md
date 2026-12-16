# WorkBuddy Linux

[中文](README-CN.md) | English

Run Tencent's WorkBuddy AI office assistant natively on Linux from the **Windows** installer — no Wine. Both editions are supported:

| Edition | Site | Accounts | Current version | Update API | Installer CDN |
|---|---|---|---|---|---|
| Domestic | workbuddy.cn | WeChat / phone | 5.13.1 | `copilot.tencent.com/v2/update` | `download.codebuddy.cn` |
| International | workbuddy.ai | Google / GitHub / X | 5.12.5 | `www.codebuddy.ai/v2/update` | `download.codebuddy.ai` |

They are **separate builds**: version numbers, accounts and backend endpoints differ, and logging into one does not log into the other. Neither edition ships an official Linux package (the download page marks Linux as domestic/app-store-only), so both are ported the same way.

## How It Works

WorkBuddy is an Electron app. The script extracts `app.asar` and resources from the Windows NSIS installer, pairs them with the Linux Electron runtime, and produces a native Linux app.

Key techniques:

- Extract the Electron app structure with 7z (NSIS + embedded `app-64.7z`)
- Detect the installer layout and version automatically: from 5.6 onwards resources live in `versions/<version>/`, older builds use root `resources/`
- Delete Windows-only `.node` native modules; the asar already ships Linux variants for the ones that matter
- For ≤5.5.x, rebuild `better-sqlite3` and patch its asar load path; from 5.6 onwards SQLite is built into Electron, so those steps are skipped

## Prerequisites

```bash
# Debian/Ubuntu
sudo apt install p7zip-full rsync dpkg

# Node.js (v18+); nvm recommended: https://github.com/nvm-sh/nvm
nvm install 22
```

## Usage

### 1. Find the latest Windows installer

Query the edition's update API (do **not** rely on the website's history page, which lags behind):

```bash
# Domestic
curl -s 'https://copilot.tencent.com/v2/update?platform=workbuddy-win32-x64-user&version=5.13.1'
# International — note the different host
curl -s 'https://www.codebuddy.ai/v2/update?platform=workbuddy-win32-x64-user&version=5.12.5'
```

Both return `version`, `url` and `sha256hash`; download the `url` and verify with `sha256sum`.

### 2. Run the porting script

```bash
chmod +x port-workbuddy-to-linux.sh

# Domestic (defaults: ~/workbuddy-linux, ~/.config/WorkBuddy, workbuddy-ai)
./port-workbuddy-to-linux.sh \
  ~/Downloads/WorkBuddy-win32-x64-user-5.13.1.46203104-61cd03a9.exe

# International — pass its own install dir, data dir and package name
./port-workbuddy-to-linux.sh \
  ~/Downloads/WorkBuddy-win32-x64-user-5.12.5.46571376-fa32a818.exe \
  ~/workbuddy-intl-linux WorkBuddy-Intl workbuddy-intl
```

Arguments: `<installer.exe> [install dir] [data dir name under ~/.config] [deb package name]`.
Keeping the data dirs separate is what lets both editions coexist without mixing logins.

The script performs up to 12 steps:

1. Extract app files from the exe (7z: NSIS + embedded archive)
2. Create the target directory
3. Copy resources (excluding Windows binaries), flattening `versions/<version>/` when present
4. Download the Linux Electron build
5. Unpack Electron
6. Delete Windows PE `.node` modules
7. Download the Node.js / Python runtimes
8. Rebuild `better-sqlite3` (only ≤5.5.x)
9. Unpack `app.asar` (only ≤5.5.x)
10. Patch the `better-sqlite3` asar load path (only ≤5.5.x)
11. Repack `app.asar` (only ≤5.5.x)
12. Generate the deb package

### 3. Install and launch

Domestic:

```bash
sudo dpkg -i ~/workbuddy-linux/workbuddy-ai_5.13.1_amd64.deb
workbuddy-ai
# or without a deb: ~/workbuddy-linux/run-workbuddy.sh
```

International:

```bash
sudo dpkg -i ~/workbuddy-intl-linux/workbuddy-intl_5.12.5_amd64.deb
workbuddy-intl
# or without a deb: ~/workbuddy-intl-linux/run-workbuddy.sh
```

| Edition | Install dir | Data dir | Command | deb |
|---|---|---|---|---|
| Domestic | `~/workbuddy-linux` | `~/.config/WorkBuddy` | `workbuddy-ai` | `workbuddy-ai_5.13.1_amd64.deb` |
| International | `~/workbuddy-intl-linux` | `~/.config/WorkBuddy-Intl` | `workbuddy-intl` | `workbuddy-intl_5.12.5_amd64.deb` |

URL schemes: `wb-cover://`, `wb-extension://`, `workbuddy-ai://`.

## Known Issues

- First launch may require signing in again
- For ≤5.5.x, if `better-sqlite3` errors, rebuild it manually:
  ```bash
  cd ~/workbuddy-linux/resources/app.asar.unpacked/node_modules/better-sqlite3
  npx @electron/rebuild --version 37.10.3 --module-dir .
  ```
  Newer builds do not contain this module.

## Technical Details

### Loading native modules from asar

Electron's asar virtual filesystem cannot load `.node` modules directly (`process.dlopen` needs a real path). For ≤5.5.x the fix was to patch `better-sqlite3/lib/database.js` to detect an asar `__dirname` and build the `.asar.unpacked` path manually. Newer builds ship platform-specific modules (e.g. `@ban-dal/os-bridge-linux-x64-gnu`, Linux `node-pty`) and select them at runtime, so removing Windows binaries is enough.

### Versions

| Component | Domestic | International |
|---|---|---|
| WorkBuddy | 5.13.1 | 5.12.5 |
| Electron | 37.10.3 | 37.10.3 |
| Node.js runtime | 22.22.2 | 22.22.2 |

## Further Reading

Two companion articles (in Chinese, by Y叔):

| Article | Content |
|---------|---------|
| [我愿称之为「越狱版」WorkBuddy](https://mp.weixin.qq.com/s/LqqhRc2Pxla_07LvajtTvQ) | Running WorkBuddy under Bottles/Wine and bridging it to the host Linux toolchain (R / Python / git / make) via a file queue |
| [没有枪没有炮我们自己造：真 Linux 版本 WorkBuddy](https://mp.weixin.qq.com/s/t5-Tub9WA5zV_lmBVZoncg) | Swapping the shell to build a true Linux build — the project in this repo |

## Invite Link

<https://workbuddy.ai/invite?code=RSXQGMGW> — the inviter gets 100 credits and the new user 350 credits.

## License

This script is for personal study and research only. Copyright of WorkBuddy AI belongs to Tencent.
