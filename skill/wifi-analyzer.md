# WiFi 信道分析器 (wifi-analyzer)

自动扫描 WiFi 环境并推荐最佳信道。支持 macOS（CoreWLAN）和 Windows（netsh），全流程自动运行。

> **隐私提示**：本 Skill 会扫描周围所有 WiFi 网络的 SSID、BSSID、信号强度等信息，扫描数据将作为对话上下文发送给 Claude 进行分析。

## 触发

`/wifi-analyzer`

## 执行流程

按以下步骤全自动执行，不需要用户手动操作任何工具或生成诊断文件。

---

### 步骤 1: 检测操作系统

```bash
uname -s
```

- 输出 `Darwin` → 走步骤 2A (macOS)
- 输出 `MINGW*` / `MSYS*` / `CYGWIN*` 或 `uname` 命令不存在 → 走步骤 2B (Windows)
- 输出 `Linux` → 检查是否 WSL（`grep -qi microsoft /proc/version 2>/dev/null`）
  - WSL：尝试通过 `cmd.exe /c` 调用 Windows netsh（走步骤 2B 的逻辑）
  - 非 WSL 的 Linux：输出错误提示 "Linux 暂不支持，请使用 macOS 或 Windows"，建议用 `nmcli -f all dev wifi list` 手动查看

---

### 步骤 2A: macOS 数据采集

通过 Python 调用系统 CoreWLAN 框架扫描。需要 Xcode Command Line Tools（通常 Claude Code 已自动安装）。

用 Bash 工具执行以下脚本：

```python
import json, sys

try:
    import objc
except ImportError:
    print(json.dumps({"error": "PyObjC not available. Run: pip3 install pyobjc-framework-CoreWLAN (or install Xcode Command Line Tools: xcode-select --install)"}))
    sys.exit(1)

try:
    objc.loadBundle('CoreWLAN',
        bundle_path='/System/Library/Frameworks/CoreWLAN.framework',
        module_globals=globals())
except Exception as e:
    print(json.dumps({"error": f"Failed to load CoreWLAN framework: {e}"}))
    sys.exit(1)

iface = CWWiFiClient.sharedWiFiClient().interface()
if not iface:
    print(json.dumps({"error": "WiFi interface not found. Is WiFi turned on?"}))
    sys.exit(1)

BAND = {0: 'unknown', 1: '2.4GHz', 2: '5GHz', 3: '6GHz'}
WIDTH = {0: 'unknown', 1: '20MHz', 2: '40MHz', 3: '80MHz', 4: '160MHz'}

# CWPHYMode enum: 0=none, 1=11a, 2=11b, 3=11g, 4=11n, 5=11ac, 6=11ax
PHY_BY_ENUM = {0: 'unknown', 1: '11a', 2: '11b', 3: '11g', 4: '11n', 5: '11ac', 6: '11ax'}

# fastestSupportedPHYMode returns same integer range; use as primary for modern macOS
PHY_BY_FASTEST = {1: '11a', 2: '11b', 3: '11g', 4: '11n', 5: '11ac', 6: '11ax'}

def safe(obj, attr, default=''):
    try:
        v = getattr(obj, attr)()
        return v if v is not None else default
    except:
        return default

def phy_label(net):
    """PHY label: prefer fastestSupportedPHYMode (works on modern macOS), fallback to phyMode."""
    # Primary: fastestSupportedPHYMode (reliable on macOS 12+, returns correct value for ax/ac)
    f = safe(net, 'fastestSupportedPHYMode', None)
    if f is not None and f in PHY_BY_FASTEST:
        return PHY_BY_FASTEST[f]
    # Fallback: phyMode enum (returns None for ac/ax on modern macOS)
    p = safe(net, 'phyMode', None)
    if p is not None and p in PHY_BY_ENUM:
        return PHY_BY_ENUM[p]
    # Last resort: guess from band + bandwidth
    ch = safe(net, 'wlanChannel', None)
    if ch:
        if ch.channelBand() == 2:  # 5GHz
            return '11ac/ax' if ch.channelWidth() >= 3 else '11a/n'
        if ch.channelBand() == 3:  # 6GHz
            return '11ax/be'
    return '11b/g/n'

def sec_label(net):
    """Security label from boolean capability flags."""
    is_open = safe(net, 'isOpen', False)
    if is_open:
        return 'open'
    sae = safe(net, 'supportsEasyConnect', False)
    psk = safe(net, 'supportsPSK', False)
    eap = safe(net, 'supportsEAP', False)
    if sae and psk:
        return 'WPA2/WPA3-Transition'
    if sae:
        return 'WPA3-SAE'
    if psk and eap:
        return 'WPA2-Ent+PSK'
    if eap:
        return 'WPA-Enterprise'
    if psk:
        return 'WPA2-PSK'
    return 'unknown'

# Supported channels per band
supported = safe(iface, 'supportedWLANChannels', []) or []
sup = {}
for c in supported:
    b = safe(c, 'channelBand', 0)
    n = safe(c, 'channelNumber', 0)
    if n:
        sup.setdefault(BAND.get(b, 'unknown'), set()).add(n)
sup = {k: sorted(v) for k, v in sup.items()}

# Current connection info
cur_ch = iface.wlanChannel()
rssi = safe(iface, 'rssiValue', 0)
noise = safe(iface, 'noiseMeasurement', 0)
connected = rssi != 0  # RSSI=0 means not connected to any AP

current = {
    'ssid': safe(iface, 'ssid') or ('not connected' if not connected else 'connected'),
    'bssid': safe(iface, 'bssid'),
    'channel': cur_ch.channelNumber() if cur_ch else None,
    'band': BAND.get(cur_ch.channelBand(), '') if cur_ch else '',
    'width': WIDTH.get(cur_ch.channelWidth(), '') if cur_ch else '',
    'rssi': rssi,
    'noise': noise,
    'snr': (rssi - noise) if connected else None,
    'tx_rate_mbps': safe(iface, 'transmitRate', 0),
    'connected': connected,
    'supported_channels': sup,
}

# Scan all networks
networks, err = iface.scanForNetworksWithName_error_(None, None)
if err:
    print(json.dumps({"error": f"WiFi scan failed: {err.localizedDescription() if hasattr(err, 'localizedDescription') else str(err)}"}))
    sys.exit(1)

aps = []
if networks:
    for net in list(networks):
        ch = net.wlanChannel()
        if not ch:
            continue  # skip networks with no channel info
        net_rssi = safe(net, 'rssiValue', 0)
        if net_rssi >= 0:
            continue  # skip invalid RSSI (0 or positive = glitch data)
        aps.append({
            'ssid': safe(net, 'ssid') or '<hidden>',
            'bssid': safe(net, 'bssid') or '<unknown>',
            'channel': ch.channelNumber(),
            'band': BAND.get(ch.channelBand(), ''),
            'width': WIDTH.get(ch.channelWidth(), ''),
            'rssi': net_rssi,
            'noise': safe(net, 'noiseMeasurement', 0),
            'phy': phy_label(net),
            'security': sec_label(net),
        })

print(json.dumps({'current': current, 'networks': aps, 'total': len(aps)},
                  indent=2, ensure_ascii=False))
```

将 JSON 输出保存到变量供步骤 3 分析。

---

### 步骤 2B: Windows 数据采集

在 Windows 上用 PowerShell 执行 `netsh wlan` 命令。

**2B-1. 将以下脚本写入临时文件再执行（避免 shell 转义问题）：**

用 Bash 工具先将脚本写入 `/tmp/wifi-scan.ps1`：

```powershell
$ErrorActionPreference = 'Stop'
# Force English output from netsh (critical for non-English Windows)
[System.Threading.Thread]::CurrentThread.CurrentUICulture = 'en-US'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# Get current interface info
$iface_raw = netsh wlan show interfaces 2>&1
if ($LASTEXITCODE -ne 0) {
    @{ error = "netsh wlan show interfaces failed (exit $LASTEXITCODE): $iface_raw" } | ConvertTo-Json
    exit 1
}
$iface = $iface_raw | Out-String

# Check if WiFi service is running
if ($iface -match 'WLAN AutoConfig.*not running|no.*wireless.*interface|没有.*无线') {
    @{ error = "WiFi is disabled or WLAN AutoConfig service is not running" } | ConvertTo-Json
    exit 1
}

$cur = @{}
if ($iface -match '(?<!B)SSID\s+:\s+(.+)') { $cur.ssid = $Matches[1].Trim() }
if ($iface -match 'BSSID\s+:\s+(.+)') { $cur.bssid = $Matches[1].Trim() }
if ($iface -match 'Channel\s+:\s+(\d+)') { $cur.channel = [int]$Matches[1] }
if ($iface -match 'Signal\s+:\s+(\d+)%') { $cur.signal_pct = [int]$Matches[1] }
if ($iface -match 'Radio type\s+:\s+(.+)') { $cur.radio = $Matches[1].Trim() }
if ($iface -match 'Transmit rate\s+:\s+(.+)') { $cur.tx_rate = $Matches[1].Trim() }
if ($iface -match 'Receive rate\s+:\s+(.+)') { $cur.rx_rate = $Matches[1].Trim() }
# Convert signal % to approximate RSSI
if ($cur.signal_pct) { $cur.rssi = [math]::Round($cur.signal_pct / 2 - 100) }
# Detect not-connected state
if (-not $cur.channel) { $cur.connected = $false } else { $cur.connected = $true }
# Determine band from channel
if ($cur.channel -and $cur.channel -le 14) { $cur.band = '2.4GHz' } elseif ($cur.channel) { $cur.band = '5GHz' }

# Scan all networks
$scan_raw = netsh wlan show networks mode=bssid 2>&1
if ($LASTEXITCODE -ne 0) {
    @{ error = "WiFi scan failed (exit $LASTEXITCODE): $scan_raw"; current = $cur } | ConvertTo-Json
    exit 1
}
$scan = $scan_raw | Out-String

# Parse: split into per-SSID blocks, then per-BSSID within each block
$aps = @()
$lines = $scan -split "`r?`n"
$current_ssid = $null

for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($line -match '^\s*SSID\s+\d+\s+:\s+(.+)') {
        $current_ssid = $Matches[1].Trim()
    }
    if ($current_ssid -and $line -match '^\s*BSSID\s+\d+\s+:\s+(.+)') {
        $bssid_val = $Matches[1].Trim()
        $rssi_val = $null
        $ch_val = $null
        $band_val = $null
        # Look ahead for Signal and Channel in next few lines
        for ($j = $i + 1; $j -lt [math]::Min($i + 10, $lines.Count); $j++) {
            if ($lines[$j] -match '^\s*(?:BSSID|SSID)\s+\d+') { break }
            if ($lines[$j] -match 'Signal\s+:\s+(\d+)%') {
                $pct = [int]$Matches[1]
                $rssi_val = [math]::Round($pct / 2 - 100)
            }
            if ($lines[$j] -match 'Channel\s+:\s+(\d+)') {
                $ch_val = [int]$Matches[1]
                $band_val = if ($ch_val -le 14) { '2.4GHz' } else { '5GHz' }
            }
        }
        # Skip invalid RSSI
        if ($rssi_val -ne $null -and $rssi_val -ge 0) { continue }
        $aps += @{
            ssid = $current_ssid
            bssid = $bssid_val
            channel = $ch_val
            band = $band_val
            rssi = $rssi_val
        }
    }
}

$result = @{
    current = $cur
    networks = $aps
    total = $aps.Count
}
$result | ConvertTo-Json -Depth 5
```

然后用 Bash 执行：

```bash
powershell -ExecutionPolicy Bypass -File /tmp/wifi-scan.ps1
```

---

### 步骤 3: 数据分析

拿到扫描 JSON 后，按以下规则分析。

**如果 `total == 0`**，跳过分析，直接输出：
> ⚠️ 未扫描到任何 WiFi 网络。请确认 WiFi 已开启，然后重试。

#### 3.1 当前连接状态评估

如果 `current.connected == false`，显示"未连接"而非数值。

| 指标 | 极好 | 良好 | 一般 | 差 |
|------|------|------|------|-----|
| SNR(dB) | ≥40 | 25-39 | 15-24 | <15 |
| RSSI(dBm) | ≥-50 | -51~-65 | -66~-75 | ≤-76 |

#### 3.2 信道占用统计（关键！必须考虑带宽扩展）

**80MHz 扩展规则**：一个 80MHz AP 实际占用 4 个连续 20MHz 信道：
- 36/80MHz → 占用 36, 40, 44, 48
- 52/80MHz → 占用 52, 56, 60, 64
- 100/80MHz → 占用 100, 104, 108, 112
- 116/80MHz → 占用 116, 120, 124, 128
- 132/80MHz → 占用 132, 136, 140, 144
- 149/80MHz → 占用 149, 153, 157, 161

**40MHz 扩展规则**（2.4GHz）：占用 2 个连续 20MHz 信道：
- 信道 1/40MHz → 占用 1, 5
- 信道 6/40MHz → 占用 6, 10
- 信道 11/40MHz → 占用 7, 11

统计时，对每个 20MHz 子信道记录：
- 占用该子信道的 AP 数量
- 其中最强信号

#### 3.3 干扰分计算

对每个 20MHz 候选信道：

```
干扰分 = Σ max(0, 100 + rssi_i)  对每个占用该信道的 AP i（且 rssi_i < 0）
```

示例：RSSI = -30 → 权重 70；RSSI = -80 → 权重 20。
**忽略 RSSI ≥ 0 的 AP**（无效数据）。

#### 3.4 推荐逻辑

**2.4GHz**：
- 只考虑非重叠信道 **1、6、11**
- 选干扰分最低的
- 三者干扰分都 > 50 时提示"2.4GHz 拥挤，建议只用 5GHz"

**5GHz 稳定优先**（20MHz）：
- 在干扰分为 0 的信道中选
- DFS 信道说明：52-64 和 100-144 为 DFS 信道，路由器需监听雷达信号，可能短暂断连
- 优先级：UNII-3 (149-165) > UNII-1 (36-48) > DFS (52-64, 100-144)
- 只在 supported_channels 范围内选

**5GHz 速度优先**（80MHz）：
- 找所有 4 个连续子信道干扰分总和最低的 80MHz 组
- 可选组：[36-48], [52-64], [100-112], [116-128], [132-144], [149-161]
- DFS 组（[52-64], [100-112], [116-128], [132-144]）干扰分加 20 惩罚
- 优先推荐非 DFS 的 80MHz 组
- 只在 supported_channels 范围内选

**6GHz 推荐**（如果设备 supported_channels 包含 6GHz 信道）：
- 6GHz 频段通常非常干净
- 优先推荐 160MHz 带宽的信道组
- 需要路由器也支持 WiFi 6E/7

---

### 步骤 4: 输出报告

格式：

```
## 📡 WiFi 信道分析报告

### 当前连接
| 项目 | 值 |
|------|-----|
| 信道 | current.channel (current.band, current.width) 或 "未连接" |
| 信号 | current.rssi dBm（按3.1评价） |
| 信噪比 | current.snr dB（按3.1评价：极好/良好/一般/差） |
| 速率 | current.tx_rate_mbps Mbps |

### 2.4GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
（列出有AP的信道 + 空闲的 1/6/11）

### 5GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
（按20MHz子信道逐行，标注80MHz组边界和DFS标记）

### 6GHz 信道分布（如有）
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|

### 🎯 推荐

| 场景 | 推荐信道 | 带宽 | 干扰分 | 理由 |
|------|---------|------|--------|------|
| 2.4GHz | X | 20MHz | X | 理由 |
| 5GHz 稳定优先 | X | 20MHz | X | 理由 |
| 5GHz 速度优先 | X | 80MHz | X | 理由 |

### 📝 操作建议
1. 登录路由器管理页面（通常是 192.168.x.1，可在 current 信息中查看网关 IP）
2. 找到无线设置 → 手动指定信道和带宽（关闭自动选择）
3. 5GHz 建议设为推荐信道，2.4GHz 如不常用可保持自动
```

## 注意事项

- **macOS**: CoreWLAN 扫描无需 sudo；需 Xcode Command Line Tools（Claude Code 通常已自动安装，否则运行 `xcode-select --install`）
- **Windows**: `netsh wlan` 无需管理员权限；脚本自动强制英文输出以兼容中文系统
- **Linux**: 暂不支持自动扫描，建议使用 `nmcli -f all dev wifi list` 手动查看
- SSID 可能显示为 `<hidden>`（隐藏网络），用 BSSID 区分
- **80MHz 带宽分析必须展开为 4 个子信道**，否则会漏算干扰
- 推荐的信道必须在设备的 `supported_channels` 范围内
- **信道法规**：
  - 中国：2.4GHz 信道 1-13，5GHz 信道 36-48 / 52-64(DFS) / 149-165
  - 美国：额外支持 UNII-2e (100-144, DFS)
  - DFS 信道：52-64 和 100-144，路由器需监听雷达信号，检测到雷达会短暂断连切换信道
