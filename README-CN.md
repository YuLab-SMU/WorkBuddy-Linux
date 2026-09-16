# WorkBuddy Linux

[中文](README-CN.md) | [English](README.md)

将腾讯 WorkBuddy AI 办公助手（Windows 版）移植到 Linux 原生运行。

## 原理

WorkBuddy 是基于 Electron 构建的应用。本项目从 Windows 安装包中提取 `app.asar` 及资源文件，配合 Linux 版 Electron 运行时，实现原生 Linux 运行——无需 Wine。

核心技术点：
- 从 NSIS 安装包（exe）中用 7z 提取 Electron 应用结构
- 替换 Windows 原生模块（better-sqlite3）为 Linux 编译版本
- 修补 asar 虚拟文件系统中 `.node` 原生模块的加载路径

## 前置要求

```bash
# Debian/Ubuntu
sudo apt install p7zip-full rsync dpkg

# Node.js (v18+)
# 推荐用 nvm: https://github.com/nvm-sh/nvm
nvm install 22
```

## 使用方法

### 1. 下载 Windows 安装包

从 [WorkBuddy 官网](https://workbuddy.ai/invite?code=RSXQGMGW) 下载 Windows 版安装包（`.exe` 文件）。

### 2. 运行移植脚本

```bash
chmod +x port-workbuddy-to-linux.sh

# 基本用法
./port-workbuddy-to-linux.sh ~/Downloads/WorkBuddy-win32-x64-user-5.5.2.exe

# 指定安装目录
./port-workbuddy-to-linux.sh ~/Downloads/WorkBuddy-win32-x64-user-5.5.2.exe /opt/workbuddy
```

脚本会自动完成以下 12 个步骤：

1. 从 exe 提取应用文件（7z 解压 NSIS + 内嵌 7z）
2. 创建目标目录
3. 复制资源文件（排除 Windows 二进制）
4. 下载 Electron Linux 版
5. 解压 Electron
6. 删除 Windows 原生模块（.node）
7. 下载 Node.js / Python 运行时
8. 重建 better-sqlite3 原生模块（针对 Electron ABI）
9. 解压 app.asar
10. 补丁 better-sqlite3 的 asar 加载路径
11. 重新打包 app.asar
12. 生成 deb 安装包

### 3. 安装

```bash
# deb 安装（推荐）
sudo dpkg -i ~/workbuddy-linux/workbuddy-ai_5.5.2_amd64.deb

# 启动
workbuddy-ai

# 卸载
sudo apt remove workbuddy-ai
```

或者不装 deb，直接运行：

```bash
~/workbuddy-linux/run-workbuddy.sh
```

## 输出

| 文件 | 说明 |
|------|------|
| `~/workbuddy-linux/workbuddy-ai_5.5.2_amd64.deb` | deb 安装包 |
| `~/workbuddy-linux/run-workbuddy.sh` | 直接运行脚本 |

安装后：
- 命令：`workbuddy-ai`
- 桌面入口：应用菜单中搜索 "WorkBuddy AI"
- 数据目录：`~/.config/WorkBuddy`
- URL Scheme：`wb-cover://`、`wb-extension://`、`workbuddy-ai://`

## 已知问题

- 首次启动可能需要重新登录
- 如果 better-sqlite3 报错，手动重新编译：
  ```bash
  cd ~/workbuddy-linux/resources/app.asar.unpacked/node_modules/better-sqlite3
  npx @electron/rebuild --version 37.10.3 --module-dir .
  ```

## 技术细节

### asar 原生模块加载

Electron 的 asar 虚拟文件系统无法直接加载 `.node` 原生模块（`process.dlopen` 需要真实文件路径）。`asar pack --unpack "*.node"` 只排除文件但不在 header 中创建重定向条目。

解决方案：修改 `better-sqlite3/lib/database.js`，检测 `__dirname` 是否在 asar 内，若是则手动构造 `.asar.unpacked` 路径加载原生模块。

### 版本信息

| 组件 | 版本 |
|------|------|
| WorkBuddy | 5.5.2 |
| Electron | 37.10.3 |
| Node.js 运行时 | 22.22.2 |

## 相关阅读

本项目配套的两篇公众号文章（作者：Y叔）：

| 文章 | 内容 |
|------|------|
| [我愿称之为「越狱版」WorkBuddy](https://mp.weixin.qq.com/s/LqqhRc2Pxla_07LvajtTvQ) | 用 Bottles/Wine 跑起 WorkBuddy，并用文件队列桥接宿主 Linux 的工具链（R / Python / git / make） |
| [没有枪没有炮我们自己造：真 Linux 版本 WorkBuddy](https://mp.weixin.qq.com/s/t5-Tub9WA5zV_lmBVZoncg) | 拆包换壳，把 Windows 版移植为原生 Linux 版，也就是本项目 |

## 邀请链接

WorkBuddy 目前限时免费开放 DeepSeek 4.1、混元 3、混元 4 Preview 等模型。注册入口：

<https://workbuddy.ai/invite?code=RSXQGMGW>

通过该链接注册，邀请人得 100 积分，被邀请人得 350 积分（积分可兑换 Tokens）。

## License

本脚本仅用于个人学习和研究。WorkBuddy AI 的版权归腾讯所有。
