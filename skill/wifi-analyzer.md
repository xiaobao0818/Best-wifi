# wifi-analyzer

Scan local WiFi environment and recommend the best channel. Works on macOS and Windows.

# WiFi 信道分析器

自动扫描 WiFi 环境并推荐最佳信道。支持 macOS（CoreWLAN）和 Windows（netsh），全流程零配置自动运行。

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

---

### 步骤 2A: macOS 数据采集

通过 Python 调用系统内置 CoreWLAN 框架扫描。**无需 sudo，无需安装任何工具。**

用 Bash 工具执行以下脚本：

```python
import objc, json, sys

objc.loadBundle('CoreWLAN',
    bundle_path='/System/Library/Frameworks/CoreWLAN.framework',
    module_globals=globals())

iface = CWWiFiClient.sharedWiFiClient().interface()
if not iface:
    print(json.dumps({"error": "WiFi interface not found. Is WiFi turned on?"}))
    sys.exit(1)

BAND = {0: 'unknown', 1: '2.4GHz', 2: '5GHz', 3: '6GHz'}
WIDTH = {0: 'unknown', 1: '20MHz', 2: '40MHz', 3: '80MHz', 4: '160MHz'}

def safe(obj, attr, default=''):
    try:
        v = getattr(obj, attr)()
        return v if v is not None else default
    except:
        return default

def phy_label(net):
    """Best-effort PHY label using boolean capability checks."""
    ax = safe(net, 'supportsPHYMode_', None)
    # Use fastestSupportedPHYMode integer → label
    f = net.fastestSupportedPHYMode()
    # Also check physicalLayerMode as bitmask
    plm = safe(net, 'physicalLayerMode', 0)
    # Simple heuristic from known values
    p = net.phyMode()
    labels = {
        1: '11a', 2: '11b', 3: '11a/n', 4: '11b/g', 5: '11b/g/n',
        6: '11g/n', 7: '11a/n/ac', 8: '11a/n/ac/ax', 9: '11b/g/n/ax',
        10: '11a/b/g/n/ac', 11: '11a/b/g/n/ac/ax',
        12: '11b/g/n/ax/be', 13: '11a/n/ac/ax/be', 14: '11a/b/g/n/ac/ax/be',
    }
    if p is not None and p in labels:
        return labels[p]
    # Fallback: guess from bandwidth
    ch = net.wlanChannel()
    if ch and ch.channelBand() == 2:  # 5GHz
        if ch.channelWidth() >= 3:
            return '11ac/ax'
        return '11a/n/ac'
    return '11b/g/n'

def sec_label(net):
    """Security label from boolean capability flags."""
    if net.isOpen():
        return 'open'
    if net.supportsEasyConnect():
        return 'WPA3-SAE'
    if net.supportsPSK() and net.supportsEAP():
        return 'WPA2/WPA3-Ent'
    if net.supportsEAP():
        return 'WPA-Enterprise'
    if net.supportsPSK():
        return 'WPA2-PSK'
    return 'unknown'

# Supported channels per band
supported = iface.supportedWLANChannels() or []
sup = {}
for c in supported:
    b = c.channelBand()
    n = c.channelNumber()
    sup.setdefault(BAND.get(b, 'unknown'), set()).add(n)
sup = {k: sorted(v) for k, v in sup.items()}

# Current connection info
cur_ch = iface.wlanChannel()
current = {
    'ssid': safe(iface, 'ssid') or 'connected',
    'bssid': safe(iface, 'bssid'),
    'channel': cur_ch.channelNumber() if cur_ch else None,
    'band': BAND.get(cur_ch.channelBand(), '') if cur_ch else '',
    'width': WIDTH.get(cur_ch.channelWidth(), '') if cur_ch else '',
    'rssi': iface.rssiValue(),
    'noise': iface.noiseMeasurement(),
    'snr': iface.rssiValue() - iface.noiseMeasurement(),
    'tx_rate_mbps': iface.transmitRate(),
    'supported_channels': sup,
}

# Scan all networks
networks, err = iface.scanForNetworksWithName_error_(None, None)
aps = []
if networks:
    for net in list(networks):
        ch = net.wlanChannel()
        aps.append({
            'ssid': safe(net, 'ssid') or '<hidden>',
            'bssid': safe(net, 'bssid'),
            'channel': ch.channelNumber(),
            'band': BAND.get(ch.channelBand(), ''),
            'width': WIDTH.get(ch.channelWidth(), ''),
            'rssi': net.rssiValue(),
            'noise': net.noiseMeasurement(),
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

**2B-1. 执行扫描脚本（用 Bash 工具运行 PowerShell）：**

```powershell
powershell -Command "
$ErrorActionPreference = 'Stop'

# Get current interface info
$iface = netsh wlan show interfaces | Out-String
$cur = @{}
if ($iface -match 'SSID\s+:\s+(.+)') { $cur.ssid = $Matches[1].Trim() }
if ($iface -match 'BSSID\s+:\s+(.+)') { $cur.bssid = $Matches[1].Trim() }
if ($iface -match 'Channel\s+:\s+(\d+)') { $cur.channel = [int]$Matches[1] }
if ($iface -match 'Signal\s+:\s+(\d+)%') { $cur.signal_pct = [int]$Matches[1] }
if ($iface -match 'Radio type\s+:\s+(.+)') { $cur.radio = $Matches[1].Trim() }
if ($iface -match 'Transmit rate\s+:\s+(.+)') { $cur.tx_rate = $Matches[1].Trim() }
if ($iface -match 'Receive rate\s+:\s+(.+)') { $cur.rx_rate = $Matches[1].Trim() }
# Convert signal % to approximate RSSI
if ($cur.signal_pct) { $cur.rssi = [math]::Round($cur.signal_pct / 2 - 100) }
# Determine band from channel
if ($cur.channel -le 14) { $cur.band = '2.4GHz' } else { $cur.band = '5GHz' }

# Get supported channels from driver info
$driver = netsh wlan show drivers | Out-String
$supported = @()
if ($driver -match 'Supported channels\s*:\s*([\s\S]+?)(?:\r\n\r\n|\Z)') {
    $ch_text = $Matches[1]
    $supported = [regex]::Matches($ch_text, '\((\d+)GHz\)') | ForEach-Object {
        @{ channel = [int]$_ .Groups[0]; band = $_.Groups[1].Value + 'GHz' }
    }
}

# Scan all networks
$scan = netsh wlan show networks mode=bssid | Out-String
$blocks = $scan -split '(?m)^$' | Where-Object { $_ -match 'SSID' }

$aps = @()
$current_block = $null
foreach ($block in $blocks) {
    if ($block -match 'SSID \d+\s+:\s+(.+)') {
        $current_block = @{ ssid = $Matches[1].Trim(); bssids = @() }
    }
    if ($current_block -and $block -match 'BSSID \d+\s+:\s+(.+)') {
        $bssid = @{ bssid = $Matches[1].Trim() }
        if ($block -match 'Signal\s+:\s+(\d+)%') {
            $bssid.signal_pct = [int]$Matches[1]
            $bssid.rssi = [math]::Round($bssid.signal_pct / 2 - 100)
        }
        if ($block -match 'Channel\s+:\s+(\d+)') {
            $bssid.channel = [int]$Matches[1]
            $bssid.band = if ($bssid.channel -le 14) { '2.4GHz' } else { '5GHz' }
        }
        if ($block -match 'Basic rates \(Mbps\)\s+:\s+(.+)') {
            $bssid.basic_rates = $Matches[1].Trim()
        }
        $current_block.bssids += $bssid
        $aps += @{
            ssid = $current_block.ssid
            bssid = $bssid.bssid
            channel = $bssid.channel
            band = $bssid.band
            rssi = $bssid.rssi
        }
    }
}

$result = @{
    current = $cur
    networks = $aps
    total = $aps.Count
    supported_channels = $supported
}
$result | ConvertTo-Json -Depth 5
"
```

---

### 步骤 3: 数据分析

拿到扫描 JSON 后，在分析中执行以下计算：

#### 3.1 当前连接状态评估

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
- 149/80MHz → 占用 149, 153, 157, 161

**40MHz 扩展规则**（2.4GHz）：占用 2 个连续 20MHz 信道。

统计时，对每个 20MHz 子信道记录：
- 占用该子信道的 AP 数量
- 其中最强信号

#### 3.3 干扰分计算

对每个 20MHz 候选信道：

```
干扰分 = Σ max(0, 100 + rssi_i)  对每个占用该信道的 AP i
```

示例：RSSI = -30 → 权重 70；RSSI = -80 → 权重 20。

#### 3.4 推荐逻辑

**2.4GHz**：
- 只考虑非重叠信道 **1、6、11**
- 选干扰分最低的
- 三者干扰分都 > 50 时提示"2.4GHz 拥挤，建议只用 5GHz"

**5GHz 稳定优先**（20MHz）：
- 在干扰分为 0 的信道中选
- 优先级：UNII-3 (149-165) > UNII-1 (36-48) > DFS (52-64)
- 只在 supported_channels 范围内选

**5GHz 速度优先**（80MHz）：
- 找所有 4 个连续子信道干扰分总和最低的 80MHz 组
- 可选组：[36-48], [52-64], [149-161]
- 避开 DFS 组除非别无选择
- 只在 supported_channels 范围内选

---

### 步骤 4: 输出报告

格式：

```
## 📡 WiFi 信道分析报告

### 当前连接
| 项目 | 值 |
|------|-----|
| 信道 | X (XGHz, XMHz) |
| 信号 | X dBm |
| 信噪比 | X dB (评价) |
| 速率 | X Mbps |

### 2.4GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
（列出有AP的信道 + 空闲的 1/6/11）

### 5GHz 信道分布
| 信道 | AP数 | 最强信号 | 干扰分 | 状态 |
|------|------|---------|--------|------|
（列出所有20MHz子信道，标注80MHz组边界）

### 🎯 推荐

| 场景 | 推荐信道 | 带宽 | 干扰分 | 理由 |
|------|---------|------|--------|------|
| 2.4GHz | X | 20MHz | X | ... |
| 5GHz 稳定优先 | X | 20MHz | X | ... |
| 5GHz 速度优先 | X | 80MHz | X | ... |

### 📝 操作建议
1. 登录路由器管理页面（通常是 192.168.x.1）
2. 找到无线设置 → 手动指定信道和带宽
3. ...
```

## 注意事项

- **macOS**: CoreWLAN 扫描无需 sudo，无需额外安装，Python3 和 objc 模块随系统自带
- **Windows**: `netsh wlan` 无需管理员权限
- SSID 可能因隐私显示为 `<hidden>`，用 BSSID 区分
- **80MHz 带宽分析必须展开为 4 个子信道**，否则会漏算干扰
- 推荐的信道必须在设备的 `supported_channels` 范围内
- 中国：2.4GHz 信道 1-13，5GHz 信道 36-48/52-64/149-165
- 美国：额外支持 UNII-2e (100-144)
