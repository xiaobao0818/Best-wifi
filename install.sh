#!/bin/bash
# Best WiFi - Skill 安装脚本
# 用法: ./install.sh

set -e

SKILL_DIR="$HOME/.claude/skills"
SKILL_FILE="wifi-analyzer.md"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$SCRIPT_DIR/skill/$SKILL_FILE"

if [ ! -f "$SOURCE" ]; then
    echo "❌ 找不到 skill 文件: $SOURCE"
    exit 1
fi

# 确保目录存在
mkdir -p "$SKILL_DIR"

# 安装
cp "$SOURCE" "$SKILL_DIR/$SKILL_FILE"
echo "✅ 安装成功: $SKILL_DIR/$SKILL_FILE"
echo ""
echo "使用方式: 在 Claude Code 中说「分析wifi」或输入 /wifi-analyzer"
