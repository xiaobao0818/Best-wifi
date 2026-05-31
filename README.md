# 📡 Best WiFi — WiFi 信道分析 Skill

> 一句话自动分析 WiFi 环境，推荐最佳信道。支持 macOS 和 Windows。

## 功能

- **自动扫描** — 调用系统原生 API 扫描所有 WiFi 网络（macOS: CoreWLAN / Windows: netsh）
- **信道占用分析** — 展开 80MHz/40MHz 带宽为子信道，精确计算干扰
- **量化干扰评分** — 基于信号强度的加权干扰分，客观比较各信道
- **智能推荐** — 分"稳定优先"和"速度优先"两档推荐最佳信道
- **跨平台** — macOS 和 Windows 全流程自动运行

## 安装

### 方法一：克隆安装（推荐）

```bash
git clone https://github.com/xiaobao0818/Best-wifi.git
cd Best-wifi
./install.sh
```

安装脚本会将 skill 文件复制到 `~/.claude/skills/` 目录。

### 方法二：一键安装

```bash
curl --fail -sSL https://raw.githubusercontent.com/xiaobao0818/Best-wifi/main/skill/wifi-analyzer.md \
  -o ~/.claude/skills/wifi-analyzer.md
```

> 建议先 `mkdir -p ~/.claude/skills` 确保目录存在。

## 使用

安装后，在 Claude Code 中说：

```
分析wifi
```

或使用 slash command：

```
/wifi-analyzer
```

Claude 会自动：
1. 检测你的操作系统
2. 调用系统 API 扫描周围所有 WiFi 网络
3. 分析 2.4GHz、5GHz（和 6GHz）信道占用情况
4. 计算每个信道的干扰评分
5. 输出分析报告并推荐最佳信道

## 输出示例

```
## 📡 WiFi 信道分析报告

### 当前连接
| 项目 | 值 |
|------|-----|
| 信道 | 36 (5GHz, 80MHz) |
| 信号 | -48 dBm (良好) |
| 信噪比 | 45 dB (极好) |
| 速率 | 1134 Mbps |

### 2.4GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
| 1 | 2 | -37 dBm | 80 | 🔴 拥挤 |
| 6 | 1 | -34 dBm | 66 | 🔴 拥挤 |
| 11 | 1 | -51 dBm | 49 | 🟡 一般 |

### 5GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
| 36 ← 36/80MHz | 1 | -44 dBm | 56 | 🔴 |
| 40 ← 36/80MHz | 1 | -44 dBm | 56 | 🔴 |
| 44 ← 36/80MHz | 1 | -44 dBm | 56 | 🔴 |
| 48 ← 36/80MHz | 1 | -44 dBm | 56 | 🔴 |
| 52 ← 52/80MHz | 1 | -30 dBm | 70 | 🔴 DFS |
| 56 ← 52/80MHz | 1 | -30 dBm | 70 | 🔴 DFS |
| 60 ← 52/80MHz | 1 | -30 dBm | 70 | 🔴 DFS |
| 64 ← 52/80MHz | 1 | -30 dBm | 70 | 🔴 DFS |
| 149 ← 149/80MHz | 1 | -67 dBm | 33 | 🟡 |
| 153 ← 149/80MHz | 1 | -67 dBm | 33 | 🟡 |
| 157 ← 149/80MHz | 1 | -67 dBm | 33 | 🟡 |
| 161 ← 149/80MHz | 1 | -67 dBm | 33 | 🟡 |
| 165 | 0 | — | 0 | 🟢 空闲 |

### 🎯 推荐
| 场景 | 推荐信道 | 带宽 | 干扰分 | 理由 |
|------|---------|------|--------|------|
| 2.4GHz | 11 | 20MHz | 49 | 三个非重叠信道中干扰最低 |
| 5GHz 稳定优先 | 165 | 20MHz | 0 | 完全空闲，无 DFS，最稳定 |
| 5GHz 速度优先 | 149 | 80MHz | 132 | 非 DFS 80MHz 组中总干扰最低 |

### 📝 操作建议
1. 登录路由器管理页面 192.168.5.1
2. 无线设置 → 5GHz 信道改为 149 / 80MHz
3. 2.4GHz 信道改为 11 / 20MHz
```

## 系统要求

| 平台 | 要求 |
|------|------|
| macOS | macOS 12+ 及 Xcode Command Line Tools（`xcode-select --install`） |
| Windows | Windows 10+，PowerShell 5.1+（系统自带） |
| Linux | 暂不支持自动扫描 |

> macOS 的 Python3 和 PyObjC 由 Xcode Command Line Tools 提供。Claude Code 通常会自动安装 CLT，如未安装请手动执行 `xcode-select --install`。

## 技术原理

### macOS
通过 Python 的 `objc` 模块加载系统内置的 **CoreWLAN** 框架：
- `CWWiFiClient.sharedWiFiClient().interface()` — 获取 WiFi 接口
- `scanForNetworksWithName_error_()` — 主动扫描所有网络
- `rssiValue()` / `noiseMeasurement()` — 获取信号和噪声
- `fastestSupportedPHYMode()` — 获取最高支持的 PHY 模式（对 WiFi 6/ac/ax 可靠返回）
- `supportedWLANChannels()` — 获取设备支持的信道列表

### Windows
通过 PowerShell 调用 `netsh wlan` 命令（强制英文输出以兼容非英文系统）：
- `netsh wlan show interfaces` — 当前连接信息
- `netsh wlan show networks mode=bssid` — 扫描所有网络（含多 BSSID）

### 干扰评分算法
```
干扰分 = Σ max(0, 100 + RSSI_i)  对每个占用该信道的 AP（RSSI < 0）
```
- RSSI = -30 dBm（极强）→ 权重 70
- RSSI = -60 dBm（中等）→ 权重 40
- RSSI = -80 dBm（弱）→ 权重 20
- RSSI ≥ 0 → 忽略（无效数据）

80MHz AP 会被展开为 4 个 20MHz 子信道分别计算干扰。

### 信道法规

| 频段 | 中国 | 美国 |
|------|------|------|
| 2.4GHz | 1-13 | 1-11 |
| 5GHz UNII-1 | 36-48 | 36-48 |
| 5GHz UNII-2 (DFS) | 52-64 | 52-64 |
| 5GHz UNII-2e (DFS) | — | 100-144 |
| 5GHz UNII-3 | 149-165 | 149-165 |

> **DFS 信道**（52-64 和 100-144）：路由器需监听雷达信号。检测到雷达时会短暂断连并自动切换信道。追求稳定性建议避开 DFS 信道。

## 项目结构

```
Best-wifi/
├── README.md              # 本文件
├── install.sh             # 安装脚本
├── LICENSE                # MIT 许可证
└── skill/
    └── wifi-analyzer.md   # Claude Code Skill 定义
```

## 隐私说明

本 Skill 运行时扫描周围所有 WiFi 网络的 SSID、BSSID、信号强度等信息。这些数据作为对话上下文发送给 Claude 进行分析，不会持久化存储到磁盘。

## License

MIT
