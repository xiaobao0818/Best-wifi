# 📡 Best WiFi — WiFi 信道分析 Skill

> 一句话自动分析 WiFi 环境，推荐最佳信道。支持 macOS 和 Windows。

## 功能

- **自动扫描** — 调用系统原生 API 扫描所有 WiFi 网络（macOS: CoreWLAN / Windows: netsh）
- **信道占用分析** — 展开 80MHz/40MHz 带宽为子信道，精确计算干扰
- **量化干扰评分** — 基于信号强度的加权干扰分，客观比较各信道
- **智能推荐** — 分"稳定优先"和"速度优先"两档推荐最佳信道
- **零配置** — 无需安装额外工具，无需 sudo，无需手动生成诊断文件

## 安装

### 方法一：自动安装（推荐）

```bash
# 克隆仓库
git clone https://github.com/xiaobao0818/Best-wifi.git

# 运行安装脚本
cd Best-wifi
./install.sh
```

安装脚本会将 skill 文件复制到 `~/.claude/skills/` 目录。

### 方法二：手动安装

```bash
# 下载 skill 文件
curl -o ~/.claude/skills/wifi-analyzer.md \
  https://raw.githubusercontent.com/xiaobao0818/Best-wifi/main/skill/wifi-analyzer.md
```

### 方法三：Claude Code 内安装

在 Claude Code 中执行：

```
/install-skill https://github.com/xiaobao0818/Best-wifi
```

## 使用

安装后，在 Claude Code 中只需说：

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
3. 分析 2.4GHz 和 5GHz 信道占用情况
4. 计算每个信道的干扰评分
5. 输出分析报告并推荐最佳信道

## 输出示例

```
## 📡 WiFi 信道分析报告

### 当前连接
| 项目 | 值 |
|------|-----|
| 信道 | 36 (5GHz, 80MHz) |
| 信号 | -48 dBm |
| 信噪比 | 45 dB (极好) |
| 速率 | 1134 Mbps |

### 5GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
| 36-48 | 2 | -44 dBm | 112 | 🔴 拥挤 |
| 52-64 | 1 | -30 dBm | 70 | 🔴 拥挤 |
| 149-161 | 1 | -67 dBm | 33 | 🟡 一般 |
| 165 | 0 | — | 0 | 🟢 空闲 |

### 🎯 推荐
| 场景 | 推荐信道 | 带宽 | 干扰分 | 理由 |
|------|---------|------|--------|------|
| 5GHz 稳定优先 | 165 | 20MHz | 0 | 完全空闲 |
| 5GHz 速度优先 | 149 | 80MHz | 33 | 干扰最低 |
```

## 系统要求

| 平台 | 要求 |
|------|------|
| macOS | Python 3（系统自带）+ PyObjC（系统自带） |
| Windows | PowerShell 5.1+（系统自带） |

无需安装任何额外软件或库。

## 技术原理

### macOS
通过 Python 的 `objc` 模块加载系统内置的 **CoreWLAN** 框架：
- `CWWiFiClient.sharedWiFiClient().interface()` — 获取 WiFi 接口
- `scanForNetworksWithName_error_()` — 主动扫描所有网络
- `rssiValue()` / `noiseMeasurement()` — 获取信号和噪声
- `supportedWLANChannels()` — 获取设备支持的信道列表

### Windows
通过 PowerShell 调用 `netsh wlan` 命令：
- `netsh wlan show interfaces` — 当前连接信息
- `netsh wlan show networks mode=bssid` — 扫描所有网络
- `netsh wlan show drivers` — 支持的信道列表

### 干扰评分算法
```
干扰分 = Σ max(0, 100 + RSSI_i)  对每个占用该信道的 AP
```
- RSSI = -30 dBm（极强）→ 权重 70
- RSSI = -60 dBm（中等）→ 权重 40
- RSSI = -80 dBm（弱）→ 权重 20

80MHz AP 会被展开为 4 个 20MHz 子信道分别计算干扰。

## 项目结构

```
Best-wifi/
├── README.md           # 本文件
├── install.sh          # 安装脚本
├── LICENSE             # MIT 许可证
└── skill/
    └── wifi-analyzer.md  # Claude Code Skill 定义
```

## License

MIT
