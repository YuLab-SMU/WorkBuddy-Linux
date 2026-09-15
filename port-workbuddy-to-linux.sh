#!/bin/bash
set -e

echo "=== WorkBuddy Linux 移植脚本 ==="
echo ""

# 配置
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKBUDDY_EXE="${1:-}"
WORKBUDDY_LINUX="${2:-$HOME/workbuddy-linux}"
ELECTRON_VERSION="37.10.3"
APP_VERSION="5.5.2"

# 显示用法
if [ -z "$WORKBUDDY_EXE" ]; then
    echo "用法: $0 <WorkBuddy安装包.exe> [安装目录]"
    echo ""
    echo "参数:"
    echo "  WorkBuddy安装包.exe    Windows 版 WorkBuddy 安装包（必需）"
    echo "  安装目录               Linux 版安装路径（默认: ~/workbuddy-linux）"
    echo ""
    echo "示例:"
    echo "  $0 ~/Downloads/WorkBuddy-win32-x64-user-5.5.2.exe"
    echo "  $0 ~/Downloads/WorkBuddy-win32-x64-user-5.5.2.exe /opt/workbuddy"
    echo ""
    echo "前置要求:"
    echo "  - 7z (p7zip-full)"
    echo "  - rsync"
    echo "  - Node.js (用于 npx)"
    echo "  - dpkg-deb (用于打包 deb)"
    echo ""
    echo "安装包下载:"
    echo "  从 https://www.workbuddy.ai/ 下载 Windows 版安装包"
    exit 1
fi

echo "安装包: $WORKBUDDY_EXE"
echo "目标目录: $WORKBUDDY_LINUX"
echo "Electron 版本: $ELECTRON_VERSION"
echo ""

# 检查 exe 文件
if [ ! -f "$WORKBUDDY_EXE" ]; then
    echo "错误: 找不到 WorkBuddy 安装包: $WORKBUDDY_EXE"
    exit 1
fi

# 检查依赖
for cmd in 7z rsync node npx dpkg-deb; do
    if ! command -v "$cmd" &> /dev/null; then
        echo "错误: 缺少依赖: $cmd"
        case "$cmd" in
            7z) echo "  安装: sudo apt install p7zip-full" ;;
            rsync) echo "  安装: sudo apt install rsync" ;;
            node|npx) echo "  安装: 从 https://nodejs.org/ 下载或使用 nvm" ;;
            dpkg-deb) echo "  安装: sudo apt install dpkg" ;;
        esac
        exit 1
    fi
done

# 提取 exe
echo "[1/12] 从 exe 提取应用文件..."
EXTRACT_DIR=$(mktemp -d)
cd "$EXTRACT_DIR"
7z x -y "$WORKBUDDY_EXE" > /dev/null 2>&1
if [ -f "\$PLUGINSDIR/app-64.7z" ]; then
    7z x -y "\$PLUGINSDIR/app-64.7z" > /dev/null 2>&1
fi

# 创建目标目录
echo "[2/12] 创建目标目录..."
mkdir -p "$WORKBUDDY_LINUX/resources"

# 复制资源文件
echo "[3/12] 复制资源文件（排除 Windows 可执行文件）..."
cd "$EXTRACT_DIR"
rsync -a --exclude='*.exe' --exclude='*.cmd' --exclude='*.dll' --exclude='*.pak' \
    resources/ "$WORKBUDDY_LINUX/resources/"
# 复制图标资源
if [ -d Assets ]; then
    cp -a Assets "$WORKBUDDY_LINUX/"
fi

# 清理临时目录
rm -rf "$EXTRACT_DIR"

# 下载 Electron Linux 版本
echo "[4/12] 下载 Electron Linux 版本..."
cd "$WORKBUDDY_LINUX"
if [ ! -f electron-linux.zip ]; then
    # 尝试多个镜像源
    for mirror in \
        "https://npmmirror.com/mirrors/electron/v${ELECTRON_VERSION}/electron-v${ELECTRON_VERSION}-linux-x64.zip" \
        "https://github.com/electron/electron/releases/download/v${ELECTRON_VERSION}/electron-v${ELECTRON_VERSION}-linux-x64.zip"; do
        echo "  尝试下载: $mirror"
        if wget -q --timeout=30 "$mirror" -O electron-linux.zip 2>/dev/null; then
            break
        fi
    done
    if [ ! -f electron-linux.zip ] || [ ! -s electron-linux.zip ]; then
        echo "错误: 无法下载 Electron，请手动下载并放置于: $WORKBUDDY_LINUX/electron-linux.zip"
        echo "  下载地址: https://github.com/electron/electron/releases/tag/v${ELECTRON_VERSION}"
        exit 1
    fi
fi

# 解压 Electron
echo "[5/12] 解压 Electron..."
unzip -q -o electron-linux.zip
chmod +x electron

# 删除 Windows 原生模块
echo "[6/12] 删除 Windows 原生模块..."
cd "$WORKBUDDY_LINUX"
find . -name "*.node" -type f -exec file {} \; | grep "PE32" | cut -d: -f1 | xargs rm -f 2>/dev/null || true

# 下载 Linux 运行时
echo "[7/12] 下载 Linux 运行时..."
mkdir -p resources/runtime
cd resources/runtime

# Node.js
if [ ! -f node.tar.gz ]; then
    wget -q "https://nodejs.org/dist/v22.22.2/node-v22.22.2-linux-x64.tar.gz"
    tar -xzf node-v22.22.2-linux-x64.tar.gz
    mv node-v22.22.2-linux-x64 node
    tar -czf node.tar.gz node
    rm -rf node node-v22.22.2-linux-x64.tar.gz
    tar -xzf node.tar.gz
fi

# Python
if [ ! -f python.tar.gz ]; then
    mkdir -p python/bin
    ln -sf /usr/bin/python3 python/bin/python3
    ln -sf /usr/bin/python3 python/python3
    ln -sf /usr/bin/python3 python/python
    tar -czf python.tar.gz python
fi

# 重建原生模块
echo "[8/12] 重建原生模块（better-sqlite3）..."
cd "$WORKBUDDY_LINUX/resources/app.asar.unpacked/node_modules/better-sqlite3"
if [ ! -f build/Release/better_sqlite3.node ] || ! file build/Release/better_sqlite3.node | grep -q "ELF"; then
    npm install --build-from-source --silent 2>/dev/null || true
    npx --yes @electron/rebuild --version "$ELECTRON_VERSION" --module-dir . --silent 2>/dev/null || true
fi

# 解压 app.asar
echo "[9/12] 解压 app.asar..."
cd "$WORKBUDDY_LINUX/resources"
if [ -f app.asar ] && [ ! -d app-extracted ]; then
    npx --yes asar extract app.asar app-extracted
fi

# 补丁 better-sqlite3：从 asar 解包目录加载原生模块
echo "[10/12] 补丁 better-sqlite3 原生模块加载路径..."
DATABASE_JS="$WORKBUDDY_LINUX/resources/app-extracted/node_modules/better-sqlite3/lib/database.js"
if [ -f "$DATABASE_JS" ] && ! grep -q "asar.unpacked" "$DATABASE_JS"; then
    cp "$DATABASE_JS" "${DATABASE_JS}.bak"
    node -e "
const fs = require('fs');
const f = '$DATABASE_JS';
let code = fs.readFileSync(f, 'utf8');
const oldLine = \"addon = DEFAULT_ADDON || (DEFAULT_ADDON = require('bindings')('better_sqlite3.node'));\";
const newCode = \`let bindingPath = null;
		if (__dirname.includes('.asar')) {
			const unpackedPath = __dirname.replace(/\\\\.asar([\\/\\\\\\\\]|\$)/, '.asar.unpacked\$1');
			const candidatePath = require('path').join(unpackedPath, '..', 'build', 'Release', 'better_sqlite3.node');
			if (require('fs').existsSync(candidatePath)) bindingPath = candidatePath;
		}
		if (bindingPath) {
			addon = DEFAULT_ADDON || (DEFAULT_ADDON = require(bindingPath));
		} else {
			addon = DEFAULT_ADDON || (DEFAULT_ADDON = require('bindings')('better_sqlite3.node'));
		}\`;
code = code.replace(oldLine, newCode);
fs.writeFileSync(f, code);
console.log('  better-sqlite3 补丁已应用');
" || { echo "  补丁失败，回滚..."; cp "${DATABASE_JS}.bak" "$DATABASE_JS"; }
else
    echo "  补丁已存在或文件不存在，跳过"
fi

# 重新打包 app.asar
echo "[11/12] 重新打包 app.asar..."
cd "$WORKBUDDY_LINUX/resources"
if [ -d app-extracted ]; then
    [ -f app.asar ] && mv app.asar app.asar.backup
    npx --yes asar pack app-extracted app.asar --unpack "*.node"
    echo "  app.asar 已重新打包（.node 文件排除到 app.asar.unpacked）"
fi

# 创建启动脚本
echo "[12/12] 打包 deb 安装包..."
cd "$WORKBUDDY_LINUX"
cat > run-workbuddy.sh << 'EOF'
#!/bin/bash
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ELECTRON="$APP_DIR/electron"
export WORKBUDDY_DATA_DIR="$HOME/.config/WorkBuddy"
mkdir -p "$WORKBUDDY_DATA_DIR"
exec "$ELECTRON" \
  --app="$APP_DIR/resources/app.asar" \
  --user-data-dir="$WORKBUDDY_DATA_DIR" \
  --no-sandbox \
  --disable-gpu \
  "$@"
EOF
chmod +x run-workbuddy.sh electron

# 构建 deb 包
DEB_DIR="$WORKBUDDY_LINUX/deb-build"
DEB_ROOT="$DEB_DIR/workbuddy-ai_${APP_VERSION}"
rm -rf "$DEB_ROOT"
mkdir -p "$DEB_ROOT/opt/workbuddy"
mkdir -p "$DEB_ROOT/usr/bin"
mkdir -p "$DEB_ROOT/usr/share/applications"
mkdir -p "$DEB_ROOT/usr/share/icons/hicolor/256x256/apps"
mkdir -p "$DEB_ROOT/DEBIAN"

# 复制应用文件
cp -a "$WORKBUDDY_LINUX/electron" "$DEB_ROOT/opt/workbuddy/"
cp -a "$WORKBUDDY_LINUX/resources" "$DEB_ROOT/opt/workbuddy/"
cp -a "$WORKBUDDY_LINUX/run-workbuddy.sh" "$DEB_ROOT/opt/workbuddy/"

# 修复 deb 包内的路径
cat > "$DEB_ROOT/opt/workbuddy/run-workbuddy.sh" << 'EOF'
#!/bin/bash
APP_DIR="/opt/workbuddy"
ELECTRON="$APP_DIR/electron"
export WORKBUDDY_DATA_DIR="$HOME/.config/WorkBuddy"
mkdir -p "$WORKBUDDY_DATA_DIR"
exec "$ELECTRON" \
  --app="$APP_DIR/resources/app.asar" \
  --user-data-dir="$WORKBUDDY_DATA_DIR" \
  --no-sandbox \
  --disable-gpu \
  "$@"
EOF
chmod 755 "$DEB_ROOT/opt/workbuddy/run-workbuddy.sh"

# 创建 /usr/bin 符号链接
ln -s /opt/workbuddy/run-workbuddy.sh "$DEB_ROOT/usr/bin/workbuddy-ai"

# 提取图标
ICON_FOUND=0
for icon in \
    "$WORKBUDDY_LINUX/Assets/Square44x44Logo.targetsize-256.png" \
    "$WORKBUDDY_LINUX/resources/app-extracted/Assets/Square44x44Logo.targetsize-256.png"; do
    if [ -f "$icon" ]; then
        cp "$icon" "$DEB_ROOT/usr/share/icons/hicolor/256x256/apps/workbuddy-ai.png"
        ICON_FOUND=1
        break
    fi
done
if [ "$ICON_FOUND" -eq 0 ]; then
    echo "  警告: 未找到图标"
fi

# .desktop 文件
cat > "$DEB_ROOT/usr/share/applications/workbuddy-ai.desktop" << 'EOF'
[Desktop Entry]
Name=WorkBuddy AI
Comment=Tencent AI Office Assistant
Exec=/opt/workbuddy/run-workbuddy.sh %u
Type=Application
StartupNotify=true
Icon=workbuddy-ai
Categories=Office;Application;
Terminal=false
MimeType=x-scheme-handler/wb-cover;x-scheme-handler/wb-extension;x-scheme-handler/workbuddy-ai;
EOF

# DEBIAN/control
INSTALLED_SIZE=$(du -sk "$DEB_ROOT/opt" | cut -f1)
cat > "$DEB_ROOT/DEBIAN/control" << EOF
Package: workbuddy-ai
Version: ${APP_VERSION}
Architecture: amd64
Maintainer: WorkBuddy Linux Port
Installed-Size: ${INSTALLED_SIZE}
Depends: libgtk-3-0, libnotify4, libnss3, libxss1, libxtst6, xdg-utils, libatspi2.0-0, libdrm2, libgbm1, libasound2
Section: utils
Priority: optional
Description: WorkBuddy AI - Tencent AI Office Assistant (Native Linux)
 Ported from Windows Electron app to run natively on Linux.
EOF

# postinst: 注册 URL schemes
cat > "$DEB_ROOT/DEBIAN/postinst" << 'EOF'
#!/bin/bash
set -e
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default workbuddy-ai.desktop x-scheme-handler/wb-cover 2>/dev/null || true
    xdg-mime default workbuddy-ai.desktop x-scheme-handler/wb-extension 2>/dev/null || true
    xdg-mime default workbuddy-ai.desktop x-scheme-handler/workbuddy-ai 2>/dev/null || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications/ 2>/dev/null || true
fi
EOF
chmod 755 "$DEB_ROOT/DEBIAN/postinst"

# prerm: 清理
cat > "$DEB_ROOT/DEBIAN/prerm" << 'EOF'
#!/bin/bash
set -e
EOF
chmod 755 "$DEB_ROOT/DEBIAN/prerm"

# 打包
DEB_FILE="$DEB_DIR/workbuddy-ai_${APP_VERSION}_amd64.deb"
dpkg-deb --build --root-owner-group "$DEB_ROOT" "$DEB_FILE" 2>/dev/null
if [ $? -eq 0 ]; then
    DEB_SIZE=$(du -h "$DEB_FILE" | cut -f1)
    cp "$DEB_FILE" "$WORKBUDDY_LINUX/"
    echo "  deb 包已生成: $WORKBUDDY_LINUX/workbuddy-ai_${APP_VERSION}_amd64.deb ($DEB_SIZE)"
else
    echo "  deb 打包失败，仍可手动运行: $WORKBUDDY_LINUX/run-workbuddy.sh"
fi

echo ""
echo "=== 移植完成！==="
echo ""
echo "方式一：deb 安装（推荐）"
echo "  sudo dpkg -i $WORKBUDDY_LINUX/workbuddy-ai_${APP_VERSION}_amd64.deb"
echo "  workbuddy-ai  # 启动"
echo ""
echo "方式二：手动运行"
echo "  $WORKBUDDY_LINUX/run-workbuddy.sh"
echo ""
echo "卸载："
echo "  sudo apt remove workbuddy-ai"
echo ""
echo "注意: 如果遇到原生模块问题，可能需要手动重新编译:"
echo "  cd $WORKBUDDY_LINUX/resources/app.asar.unpacked/node_modules/better-sqlite3"
echo "  npx @electron/rebuild --version $ELECTRON_VERSION --module-dir ."
