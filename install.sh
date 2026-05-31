#!/bin/bash
# Best WiFi - Skill 安装脚本
# 用法: ./install.sh [--help] [--force]

set -e

SKILL_DIR="$HOME/.claude/skills"
SKILL_FILE="wifi-analyzer.md"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$SCRIPT_DIR/skill/$SKILL_FILE"
FORCE=false

# Parse arguments
for arg in "$@"; do
    case "$arg" in
        -h|--help)
            echo "Best WiFi Skill Installer"
            echo ""
            echo "Usage: ./install.sh [--force]"
            echo ""
            echo "Options:"
            echo "  --force    Overwrite existing installation without prompting"
            echo "  --help     Show this help message"
            echo ""
            echo "Installs wifi-analyzer skill to $SKILL_DIR/$SKILL_FILE"
            echo "After installation, use '/wifi-analyzer' or say '分析wifi' in Claude Code."
            exit 0
            ;;
        --force)
            FORCE=true
            ;;
    esac
done

if [ ! -f "$SOURCE" ]; then
    echo "❌ 找不到 skill 文件: $SOURCE"
    exit 1
fi

# Pre-flight: check Python3 + PyObjC availability
if command -v python3 &>/dev/null; then
    if ! python3 -c "import objc" 2>/dev/null; then
        echo "⚠️  PyObjC 未安装。macOS 扫描功能需要 PyObjC。"
        echo "   安装方式: pip3 install pyobjc-framework-CoreWLAN"
        echo "   或安装 Xcode Command Line Tools: xcode-select --install"
        echo ""
    fi
else
    echo "⚠️  Python3 未找到。macOS 扫描功能需要 Python3。"
    echo "   安装 Xcode Command Line Tools: xcode-select --install"
    echo ""
fi

# 确保目录存在
mkdir -p "$SKILL_DIR"

# 检查是否已安装，提示确认覆盖
if [ -f "$SKILL_DIR/$SKILL_FILE" ] && [ "$FORCE" = false ]; then
    echo "⚠️  已存在安装: $SKILL_DIR/$SKILL_FILE"
    read -p "   是否覆盖? [y/N] " confirm
    case "$confirm" in
        [yY]|[yY][eE][sS]) ;;
        *) echo "已取消安装。"; exit 0 ;;
    esac
    # Backup existing file
    cp "$SKILL_DIR/$SKILL_FILE" "$SKILL_DIR/$SKILL_FILE.bak"
    echo "   已备份旧版本 → $SKILL_DIR/$SKILL_FILE.bak"
fi

# 安装
cp "$SOURCE" "$SKILL_DIR/$SKILL_FILE"
echo "✅ 安装成功: $SKILL_DIR/$SKILL_FILE"
echo ""
echo "使用方式: 在 Claude Code 中说「分析wifi」或输入 /wifi-analyzer"
