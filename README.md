<p align="center">
  <img src="assets/logo.png" width="160" alt="RazerMenuBar logo">
</p>

<h1 align="center">RazerMenuBar</h1>
<p align="center">Razer Huntsman TE lighting for macOS</p>

A tiny native macOS menu‑bar app that drives the per‑key RGB lighting of the
**Razer Huntsman Tournament Edition** (USB `1532:0243`) on Apple Silicon —
no Synapse, no Electron, no kernel extension.

> 一个原生的 macOS 菜单栏小程序,在 Apple Silicon 上驱动
> **Razer Huntsman Tournament Edition**(USB `1532:0243`)的逐键 RGB 灯光 ——
> 不需要 Synapse、不用 Electron、不装内核扩展。

*(README: English first, 中文版见下方。)*

---

## English

### Features
- **Solid color** — pick any color from the system color panel + a brightness slider.
- **Per‑key reactive** — press a key, that key lights a random color and fades out;
  fade duration is adjustable. Each key fades independently.
- **Random steady** — every key a different random color, always on; the palette
  automatically re‑shuffles every 10 minutes.
- **Off** — turn all lighting off.
- **Hotplug‑safe** — event‑driven (IOKit) reconnect. Unplug / replug / switch USB
  hubs and the current mode is re‑applied automatically. No polling, no CPU cost.

### Requirements
- Apple Silicon Mac, macOS 11+.
- Xcode command‑line tools (`clang`, `swiftc`).
- A Razer Huntsman Tournament Edition keyboard.

### Build & install
```sh
./build.sh
```
This compiles the C engine + Swift app, assembles `RazerMenuBar.app`, signs it
with a stable self‑signed identity, and installs it to **/Applications**.

> First time only: create the signing identity once (any name, it just needs to be
> stable so the permission below survives rebuilds). The script signs with an
> identity named `RazerMenuBar Dev`. To create one without Xcode:
> Keychain Access → Certificate Assistant → *Create a Certificate…* →
> name `RazerMenuBar Dev`, type **Code Signing**, self‑signed. (Ad‑hoc signing
> also works but you must re‑grant the permission below after every rebuild.)

### First‑run permission (important)
The app talks to the keyboard through the HID feature interface and listens for
key presses, both of which require **Input Monitoring**:

1. Launch the app → it prompts for permission.
2. System Settings → Privacy & Security → **Input Monitoring** → enable **RazerMenuBar**.
3. **Quit and relaunch the app** (the permission only takes effect after a restart).

### Usage
Click the keyboard icon in the menu bar:
- **Solid** + *Pick color…* + brightness slider
- **Per‑key reactive** + fade‑duration slider
- **Random steady**
- **Off**

### How it works (notes for anyone fighting the same keyboard on macOS)
Getting this keyboard to light on modern macOS took some reverse engineering. The
key findings:

1. **Use the HID feature path, not legacy IOUSB.** `librazermacos` sends reports
   via `IOUSBDeviceInterface->DeviceRequest` (a control transfer); on modern macOS
   the device ACKs success but **nothing renders**. The working path is
   `IOHIDDeviceSetReport(kIOHIDReportTypeFeature, reportID 0, 90 bytes)` to the
   keyboard's vendor HID interface (USB interface 2, `usagePage 0x01 / usage 0x02`,
   `maxFeatureReportSize == 90`).
2. **Input Monitoring permission is mandatory** — without it `IOHIDDeviceOpen`
   returns `0xe00002e2` (`kIOReturnNotPermitted`).
3. **Driver mode + custom matrix frame.** Sending a plain "static effect" command
   is not enough. You must `set_device_mode(0x03)` (DRIVER), then push a full
   per‑key **custom matrix frame** (`extended_matrix_set_custom_frame` per row)
   and display it (`extended_matrix_effect_custom_frame`). All reports use
   transaction id `0x3F`. The matrix is **6 rows × 18 columns**.
4. **Keep the `IOHIDManager` alive** for the lifetime of the device. Releasing it
   tears down the device connection, after which `SetReport` *succeeds* but does
   nothing — the exact same misleading symptom as the legacy path.
5. **Sign with a stable identity.** Ad‑hoc signatures change their cdhash on every
   rebuild, so the TCC Input‑Monitoring grant is lost each time. A stable
   self‑signed certificate keeps the grant across rebuilds.

The keycode→matrix map (`src/KeyMap.swift`) was derived from razer‑macos's ripple
animation table and verified on real hardware. Note the TE is tenkeyless, so all
physical keys live in columns 0–17.

### Project layout
```
src/razer_engine.{h,c}   C lighting engine (IOHID + hotplug, event-driven)
src/AppDelegate.swift     menu-bar UI, modes, fade/cycle timers
src/KeyMonitor.swift      CGEventTap key listener (per-key reactive)
src/KeyMap.swift          macOS keycode → keyboard matrix (row, col)
src/main.swift            entry point (LSUIElement, no Dock icon)
src/Bridging.h            Swift ↔ C bridge
vendor/librazermacos/     vendored report builders + CRC (GPLv2, see below)
build.sh                  one-shot build + sign + install
```

### Credits & license
The USB/HID protocol code in `vendor/librazermacos/`
(`razercommon.*`, `razerchromacommon.*`) comes from
[**librazermacos**](https://github.com/1kc/librazermacos) by 1kc, itself derived
from the [**openrazer**](https://github.com/openrazer/openrazer) project. Huge
thanks to both — they did the hard protocol work.

Because it links GPL code, **this project is licensed under the GNU General Public
License v2** (see [`LICENSE`](LICENSE)).

---

## 中文

### 功能
- **常亮** —— 系统调色板任选颜色 + 亮度滑块。
- **逐键点击亮** —— 按哪个键,哪个键就亮一个随机色然后渐隐;渐隐时长可调,
  每个键各自独立淡出。
- **随机长亮** —— 每个键各自一个随机色、常亮不灭;调色板**每 10 分钟自动换一拨**。
- **全部关闭** —— 关掉所有灯光。
- **拔插自愈** —— 基于 IOKit 的事件驱动重连。拔插键盘 / 换 USB hub 后会自动重新应用
  当前模式。零轮询、零 CPU 占用。

### 环境要求
- Apple Silicon Mac,macOS 11 以上。
- Xcode 命令行工具(`clang`、`swiftc`)。
- 一把 Razer Huntsman Tournament Edition 键盘。

### 编译与安装
```sh
./build.sh
```
脚本会编译 C 引擎 + Swift App,组装 `RazerMenuBar.app`,用稳定的自签名证书签名,
并安装到 **/Applications**。

> 仅首次需要:先建一个签名证书(名字随意,关键是稳定,这样下面的权限重编后不失效)。
> 脚本用的证书名是 `RazerMenuBar Dev`。不用 Xcode 的建法:
> 钥匙串访问 → 证书助理 → *创建证书…* → 名称填 `RazerMenuBar Dev`、
> 类型选**代码签名(Code Signing)**、自签名即可。(也可以用 ad‑hoc 签名,但那样每次
> 重编后都要重新授权下面的权限。)

### 首次运行授权(重要)
App 通过 HID feature 接口与键盘通信,并监听按键,两者都需要 **输入监控** 权限:

1. 启动 App → 会弹出授权提示。
2. 系统设置 → 隐私与安全性 → **输入监控** → 勾选 **RazerMenuBar**。
3. **完全退出并重新打开 App**(权限必须重启后才生效)。

### 使用
点菜单栏的键盘图标:
- **常亮** + *选择颜色…* + 亮度滑块
- **逐键点击亮** + 渐隐时长滑块
- **随机长亮**
- **全部关闭**

### 原理(给同样在 macOS 上折腾这把键盘的人)
让这把键盘在新版 macOS 上点亮花了一番逆向。关键结论:

1. **走 HID feature 路径,别用 legacy IOUSB。** `librazermacos` 用
   `IOUSBDeviceInterface->DeviceRequest`(控制传输)发报文;在新版 macOS 上设备
   回 ACK 成功**却不渲染**。正确路径是
   `IOHIDDeviceSetReport(kIOHIDReportTypeFeature, reportID 0, 90 字节)`,发到键盘的
   厂商 HID 接口(USB interface 2,`usagePage 0x01 / usage 0x02`,
   `maxFeatureReportSize == 90`)。
2. **必须有"输入监控"权限** —— 否则 `IOHIDDeviceOpen` 返回 `0xe00002e2`
   (`kIOReturnNotPermitted`)。
3. **驱动模式 + 自定义矩阵帧。** 光发一条 "static effect" 命令不够。必须先
   `set_device_mode(0x03)`(DRIVER),再逐行推完整的逐键 **custom matrix frame**
   (`extended_matrix_set_custom_frame`),最后显示(`extended_matrix_effect_custom_frame`)。
   所有报文 transaction id = `0x3F`。矩阵是 **6 行 × 18 列**。
4. **让 `IOHIDManager` 与设备同寿命。** 释放它会拆掉设备连接,之后 `SetReport`
   *返回成功* 却毫无作用 —— 和 legacy 路径一模一样的迷惑症状。
5. **用稳定签名身份。** ad‑hoc 签名每次重编 cdhash 都变,TCC 的输入监控授权随之失效;
   稳定的自签名证书能让授权跨重编一直有效。

键码→矩阵映射(`src/KeyMap.swift`)源自 razer‑macos 的 ripple 动画表,并在真机上校准过。
注意 TE 是 TKL 无小键盘,所有物理键都落在第 0–17 列。

### 项目结构
```
src/razer_engine.{h,c}   C 灯光引擎(IOHID + 事件驱动热插拔)
src/AppDelegate.swift     菜单栏 UI、模式、渐隐/换色定时器
src/KeyMonitor.swift      CGEventTap 按键监听(逐键反应式)
src/KeyMap.swift          macOS 键码 → 键盘矩阵 (行, 列)
src/main.swift            入口(LSUIElement,无 Dock 图标)
src/Bridging.h            Swift ↔ C 桥接
vendor/librazermacos/     vendored 报文构造 + CRC(GPLv2,见下)
build.sh                  一键编译 + 签名 + 安装
```

### 致谢与许可证
`vendor/librazermacos/` 里的 USB/HID 协议代码(`razercommon.*`、`razerchromacommon.*`)
来自 1kc 的 [**librazermacos**](https://github.com/1kc/librazermacos),它又源自
[**openrazer**](https://github.com/openrazer/openrazer) 项目。非常感谢这两个项目 ——
协议这块硬骨头是他们啃的。

由于链接了 GPL 代码,**本项目采用 GNU 通用公共许可证 v2(GPLv2)**,见
[`LICENSE`](LICENSE)。
