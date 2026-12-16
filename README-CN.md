# WorkBuddy Linux

[中文](README-CN.md) | [English](README.md)

把腾讯 WorkBuddy AI 办公助手的 **Windows 版**移植到 Linux 原生运行——不用 Wine。国内版和国际版都支持：

| 版本 | 站点 | 账号体系 | 当前版本 | 更新 API | 安装包 CDN |
|------|------|----------|----------|----------|------------|
| 国内版 | workbuddy.cn | 微信 / 手机号 | 5.13.1 | `copilot.tencent.com/v2/update` | `download.codebuddy.cn` |
| 国际版 | workbuddy.ai | Google / GitHub / X | 5.12.5 | `www.codebuddy.ai/v2/update` | `download.codebuddy.ai` |

两者是**不同的构建**：版本号、账号、后端端点都不同，一个版本的登录状态不带到另一个。两边都没有官方 Linux 包（官网把 Linux 标为「仅国内 / 仅应用商店」），所以都走同一套移植流程。

## 原理

WorkBuddy 是 Electron 应用。脚本从 Windows NSIS 安装包里提取 `app.asar` 和资源文件，配上 Linux 版 Electron 运行时，得到原生 Linux 应用。

核心技术点：

- 用 7z 解 NSIS + 内嵌的 `app-64.7z`，提取 Electron 应用结构
- 自动识别安装包布局与版本：5.6+ 资源在 `versions/<版本号>/`，旧版在根目录 `resources/`
- 删除 Windows 专用的 `.node` 原生模块；asar 里已自带需要用到的 Linux 版本
- ≤5.5.x 需要重建 `better-sqlite3` 并修补 asar 加载路径；5.6+ 改用 Electron 内置 SQLite，这些步骤自动跳过

## 前置要求

```bash
# Debian/Ubuntu
sudo apt install p7zip-full rsync dpkg

# Node.js (v18+)，推荐 nvm: https://github.com/nvm-sh/nvm
nvm install 22
```

## 使用方法

### 1. 找最新 Windows 安装包

查各版本自带的更新 API（**不要**只看官网历史版本页，它更新滞后）：

```bash
# 国内版
curl -s 'https://copilot.tencent.com/v2/update?platform=workbuddy-win32-x64-user&version=5.13.1'
# 国际版 —— 注意域名不同
curl -s 'https://www.codebuddy.ai/v2/update?platform=workbuddy-win32-x64-user&version=5.12.5'
```

返回里有 `version` / `url` / `sha256hash`；下载 `url` 后用 `sha256sum` 校验。

### 2. 运行移植脚本

```bash
chmod +x port-workbuddy-to-linux.sh

# 国内版（默认：~/workbuddy-linux、~/.config/WorkBuddy、workbuddy-ai）
./port-workbuddy-to-linux.sh \
  ~/Downloads/WorkBuddy-win32-x64-user-5.13.1.46203104-61cd03a9.exe

# 国际版——单独指定安装目录、数据目录名和 deb 包名
./port-workbuddy-to-linux.sh \
  ~/Downloads/WorkBuddy-win32-x64-user-5.12.5.46571376-fa32a818.exe \
  ~/workbuddy-intl-linux WorkBuddy-Intl workbuddy-intl
```

参数顺序：`<安装包.exe> [安装目录] [~/.config 下的数据目录名] [deb 包名]`。
数据目录分开，是两版登录状态互不干扰的关键。

脚本最多完成 12 步：

1. 从 exe 提取应用文件（7z 解 NSIS + 内嵌包）
2. 创建目标目录
3. 复制资源（排除 Windows 二进制），遇到 `versions/<版本号>/` 自动摊平
4. 下载 Linux 版 Electron
5. 解压 Electron
6. 删除 Windows PE 格式的 `.node` 模块
7. 下载 Node.js / Python 运行时
8. 重建 better-sqlite3（仅 ≤5.5.x）
9. 解压 app.asar（仅 ≤5.5.x）
10. 补丁 better-sqlite3 的 asar 加载路径（仅 ≤5.5.x）
11. 重新打包 app.asar（仅 ≤5.5.x）
12. 生成 deb 安装包

### 3. 安装与启动

国内版：

```bash
sudo dpkg -i ~/workbuddy-linux/workbuddy-ai_5.13.1_amd64.deb
workbuddy-ai
# 或不装 deb：~/workbuddy-linux/run-workbuddy.sh
```

国际版：

```bash
sudo dpkg -i ~/workbuddy-intl-linux/workbuddy-intl_5.12.5_amd64.deb
workbuddy-intl
# 或不装 deb：~/workbuddy-intl-linux/run-workbuddy.sh
```

| 版本 | 安装目录 | 数据目录 | 命令 | deb |
|------|----------|----------|------|-----|
| 国内版 | `~/workbuddy-linux` | `~/.config/WorkBuddy` | `workbuddy-ai` | `workbuddy-ai_5.13.1_amd64.deb` |
| 国际版 | `~/workbuddy-intl-linux` | `~/.config/WorkBuddy-Intl` | `workbuddy-intl` | `workbuddy-intl_5.12.5_amd64.deb` |

URL Scheme：`wb-cover://`、`wb-extension://`、`workbuddy-ai://`。

## 已知问题

- 首次启动可能需要重新登录
- ≤5.5.x 若 better-sqlite3 报错，手动重新编译：
  ```bash
  cd ~/workbuddy-linux/resources/app.asar.unpacked/node_modules/better-sqlite3
  npx @electron/rebuild --version 37.10.3 --module-dir .
  ```
  新版本已无此模块，无需该操作。

## 技术细节

### asar 原生模块加载

Electron 的 asar 虚拟文件系统不能直接加载 `.node`（`process.dlopen` 需要真实路径）。≤5.5.x 的解法是修改 `better-sqlite3/lib/database.js`，检测 `__dirname` 是否在 asar 内，再手动构造 `.asar.unpacked` 路径。新版本自带按平台分包的模块（如 `@ban-dal/os-bridge-linux-x64-gnu`、Linux 版 node-pty）并在运行时选择，删掉 Windows 二进制即可。

### 版本信息

| 组件 | 国内版 | 国际版 |
|------|--------|--------|
| WorkBuddy | 5.13.1 | 5.12.5 |
| Electron | 37.10.3 | 37.10.3 |
| Node.js 运行时 | 22.22.2 | 22.22.2 |

## 相关阅读

本项目配套的两篇公众号文章（作者：Y叔）：

| 文章 | 内容 |
|------|------|
| [我愿称之为「越狱版」WorkBuddy](https://mp.weixin.qq.com/s/LqqhRc2Pxla_07LvajtTvQ) | 用 Bottles/Wine 跑起 WorkBuddy，并用文件队列桥接宿主 Linux 的工具链（R / Python / git / make） |
| [没有枪没有炮我们自己造：真 Linux 版本 WorkBuddy](https://mp.weixin.qq.com/s/t5-Tub9WA5zV_lmBVZoncg) | 拆包换壳，把 Windows 版移植为原生 Linux 版，也就是本项目 |

## 邀请链接

<https://workbuddy.ai/invite?code=RSXQGMGW> —— 邀请人得 100 积分，被邀请人得 350 积分。

## License

本脚本仅用于个人学习和研究。WorkBuddy AI 的版权归腾讯所有。
