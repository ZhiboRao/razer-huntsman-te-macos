//
//  AppDelegate.swift — 菜单栏 App 主体 / menu-bar app controller.
//
//  三功能 / three features:
//    ① 常亮:调色板选色 + 亮度滑块 / solid color via color panel + brightness.
//    ② 点击亮:监听按键 → 每键随机色 → 可调时长渐隐 / per-key random + fade.
//    ③ 全部关闭 / turn everything off.
//
//  所有灯光写入通过串行队列 lightQueue,避免主线程阻塞 + 串行化设备访问。
//  All lighting writes go through the serial lightQueue to keep the main
//  thread responsive and serialize device access.
//

import Cocoa

/// 调试日志(写到已重定向至 /tmp/razermenubar.log 的 stderr)。
/// Debug logging (to stderr, which main.swift redirects to the log file).
func dbg(_ s: String) {
    fputs("[swift] \(s)\n", stderr)
    fflush(stderr)
}

/// 工作模式 / operating mode.
private enum Mode {
    case solid         // 常亮单色 / solid color
    case clickPerKey   // 逐键点击亮 / per-key reactive
    case randomSteady  // 随机长亮 / per-key random, steady
    case off           // 关闭 / off
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - 状态 / state

    private var mode: Mode = .off
    private var color = NSColor.systemGreen
    private var brightness: UInt8 = 255
    private var fadeDuration: Double = 1.5  // 秒 / seconds

    // MARK: - 基础设施 / infrastructure

    private let lightQueue = DispatchQueue(label: "com.rhc.razermenubar.light")
    private let keyMonitor = KeyMonitor()
    private var fadeTimer: Timer?
    private var randomTimer: Timer?  // 随机长亮的定时换色 / random-steady re-shuffle
    private static let randomCycleSeconds: TimeInterval = 600  // 10 分钟

    // 逐键反应式状态(6×18 扁平化,index = row*18 + col)。
    // Per-key reactive state (6×18 flattened, index = row*18 + col).
    private static let rows = 6, cols = 18, cells = 6 * 18
    private var keyStart = [Date?](repeating: nil, count: cells)
    private var keyRGB = [(UInt8, UInt8, UInt8)](repeating: (0, 0, 0),
                                                 count: cells)

    private var statusItem: NSStatusItem!
    private var solidItem: NSMenuItem!
    private var clickItem: NSMenuItem!
    private var randomItem: NSMenuItem!
    private var offItem: NSMenuItem!
    private var fadeLabel: NSTextField!

    // MARK: - 生命周期 / lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildStatusItem()
        buildMenu()

        // 尝试打开设备;失败=缺"输入监控"权限,提示用户。
        // Try to open the device; failure means missing Input Monitoring.
        lightQueue.async {
            let ok = rz_open()
            dbg("applicationDidFinishLaunching rz_open => \(ok)")
            if ok {
                rz_off()  // 启动=全灭待命 / start dark, idle.
            } else {
                DispatchQueue.main.async { self.showPermissionAlert() }
            }
        }

        // 事件驱动:设备(重)插上并就绪时,自动重应用当前模式。
        // Event-driven: when the device (re)connects, re-apply the current mode.
        rz_set_reconnect_handler {
            DispatchQueue.main.async {
                (NSApp.delegate as? AppDelegate)?.reapplyCurrentMode()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopFade()
        keyMonitor.stop()
        lightQueue.sync { rz_off(); rz_close() }
    }

    // MARK: - 菜单栏 / status item + menu

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "keyboard",
                             accessibilityDescription: "Razer") {
            statusItem.button?.image = img
        } else {
            statusItem.button?.title = "RZ"
        }
    }

    private func buildMenu() {
        let menu = NSMenu()

        let header = NSMenuItem(title: "Razer Huntsman TE", action: nil,
                                keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        solidItem = NSMenuItem(title: "常亮 / Solid",
                               action: #selector(selectSolid),
                               keyEquivalent: "")
        solidItem.target = self
        menu.addItem(solidItem)

        let pick = NSMenuItem(title: "选择颜色… / Pick color…",
                              action: #selector(pickColor), keyEquivalent: "")
        pick.target = self
        menu.addItem(pick)

        menu.addItem(makeSliderItem(
            title: "亮度 / Brightness", minV: 0, maxV: 255,
            value: Double(brightness), action: #selector(brightnessChanged(_:)),
            labelRef: nil))

        menu.addItem(.separator())

        clickItem = NSMenuItem(title: "逐键点击亮(随机+渐隐) / Per-key reactive",
                               action: #selector(toggleClick),
                               keyEquivalent: "")
        clickItem.target = self
        menu.addItem(clickItem)

        var lbl: NSTextField?
        menu.addItem(makeSliderItem(
            title: "渐隐时长 / Fade: \(fmt(fadeDuration))s",
            minV: 0.3, maxV: 3.0, value: fadeDuration,
            action: #selector(fadeChanged(_:)), labelRef: &lbl))
        fadeLabel = lbl

        menu.addItem(.separator())

        randomItem = NSMenuItem(title: "随机长亮(每键随机色) / Random steady",
                                action: #selector(selectRandomSteady),
                                keyEquivalent: "")
        randomItem.target = self
        menu.addItem(randomItem)

        menu.addItem(.separator())

        offItem = NSMenuItem(title: "全部关闭 / Off", action: #selector(selectOff),
                             keyEquivalent: "")
        offItem.target = self
        menu.addItem(offItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 / Quit", action: #selector(quit),
                              keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshChecks()
    }

    /// 构造 "标题 + 滑块" 的菜单项 / build a "label + slider" menu item.
    private func makeSliderItem(title: String, minV: Double, maxV: Double,
                                value: Double, action: Selector,
                                labelRef: UnsafeMutablePointer<NSTextField?>?)
        -> NSMenuItem {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 230, height: 48))

        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 14, y: 26, width: 205, height: 16)
        label.font = .menuFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        container.addSubview(label)
        if let ref = labelRef { ref.pointee = label }

        let slider = NSSlider(value: value, minValue: minV, maxValue: maxV,
                              target: self, action: action)
        slider.frame = NSRect(x: 14, y: 6, width: 205, height: 18)
        slider.isContinuous = true
        container.addSubview(slider)

        let item = NSMenuItem()
        item.view = container
        return item
    }

    private func refreshChecks() {
        solidItem.state = (mode == .solid) ? .on : .off
        clickItem.state = (mode == .clickPerKey) ? .on : .off
        randomItem.state = (mode == .randomSteady) ? .on : .off
        offItem.state = (mode == .off) ? .on : .off
    }

    // MARK: - 动作 / actions

    @objc private func selectSolid() {
        mode = .solid
        stopFade()
        stopRandomCycle()
        keyMonitor.stop()
        refreshChecks()
        applySolid()
    }

    @objc private func pickColor() {
        let panel = NSColorPanel.shared
        panel.color = color
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        color = sender.color
        if mode != .solid {
            mode = .solid
            stopFade()
            stopRandomCycle()
            keyMonitor.stop()
            refreshChecks()
        }
        applySolid()
    }

    @objc private func brightnessChanged(_ sender: NSSlider) {
        brightness = UInt8(max(0, min(255, sender.intValue)))
        let b = brightness
        lightQueue.async { rz_set_brightness(b) }
    }

    @objc private func toggleClick() {
        if mode == .clickPerKey {
            selectOff()
            return
        }
        mode = .clickPerKey
        stopFade()
        stopRandomCycle()
        clearKeyState()
        refreshChecks()
        // 进入逐键模式:先全灭等按键,亮度拉满(渐隐靠每键颜色衰减实现)。
        // Per-key mode: start dark, brightness full; fade is done per-key in
        // the frame buffer, not via global brightness.
        lightQueue.async {
            rz_set_brightness(255)
            rz_push_solid(0, 0, 0)  // 全黑帧待命 / black frame, idle.
        }
        keyMonitor.onKeyDown = { [weak self] code in self?.handleKeyDown(code) }
        if !keyMonitor.start() {
            showPermissionAlert()
        }
    }

    @objc private func selectRandomSteady() {
        mode = .randomSteady
        stopFade()
        keyMonitor.stop()
        refreshChecks()
        pushRandomFrame()
        startRandomCycle()  // 每 10 分钟自动换一拨随机色 / re-shuffle every 10 min.
    }

    /// 推一帧随机色(按当前亮度)/ push one random frame at current brightness.
    private func pushRandomFrame() {
        let bright = brightness
        lightQueue.async {
            rz_set_brightness(bright)
            rz_push_random()  // 每键随机色,长亮 / per-key random, steady.
        }
    }

    private func startRandomCycle() {
        randomTimer?.invalidate()
        let t = Timer(timeInterval: AppDelegate.randomCycleSeconds,
                      repeats: true) { [weak self] _ in self?.pushRandomFrame() }
        RunLoop.main.add(t, forMode: .common)
        randomTimer = t
    }

    private func stopRandomCycle() {
        randomTimer?.invalidate()
        randomTimer = nil
    }

    @objc private func selectOff() {
        mode = .off
        stopFade()
        stopRandomCycle()
        keyMonitor.stop()
        refreshChecks()
        lightQueue.async { rz_off() }
    }

    @objc private func fadeChanged(_ sender: NSSlider) {
        fadeDuration = sender.doubleValue
        fadeLabel?.stringValue = "渐隐时长 / Fade: \(fmt(fadeDuration))s"
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 灯光逻辑 / lighting logic

    private func applySolid() {
        let (r, g, b) = rgb(color)
        let bright = brightness
        lightQueue.async {
            rz_set_brightness(bright)
            rz_push_solid(r, g, b)
        }
    }

    /// 按键触发:把对应键设成随机色并记下起始时刻,由定时器逐键渐隐。
    /// Key press: assign that key a random color + timestamp; the timer fades
    /// each key independently in the frame buffer.
    private func handleKeyDown(_ code: Int) {
        guard mode == .clickPerKey else { return }
        guard let (r, c) = KeyMap.table[code] else { return }  // 未映射键忽略
        let idx = r * AppDelegate.cols + c
        keyRGB[idx] = (UInt8.random(in: 0...255),
                       UInt8.random(in: 0...255),
                       UInt8.random(in: 0...255))
        keyStart[idx] = Date()
        startFadeIfNeeded()
    }

    private func startFadeIfNeeded() {
        if fadeTimer != nil { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) {
            [weak self] _ in self?.tickFade()
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    /// 渲染一帧:每个活跃键按 elapsed/fadeDuration 衰减;无活跃键则停表。
    /// Render one frame: each active key decays by elapsed/fadeDuration; stop
    /// the timer once nothing is active.
    private func tickFade() {
        var buf = [UInt8](repeating: 0, count: AppDelegate.cells * 3)
        var anyActive = false
        let now = Date()
        for idx in 0..<AppDelegate.cells {
            guard let start = keyStart[idx] else { continue }
            let elapsed = now.timeIntervalSince(start)
            if elapsed >= fadeDuration {
                keyStart[idx] = nil
                continue
            }
            anyActive = true
            let level = 1.0 - (elapsed / fadeDuration)
            let (r, g, b) = keyRGB[idx]
            buf[idx * 3 + 0] = UInt8(Double(r) * level)
            buf[idx * 3 + 1] = UInt8(Double(g) * level)
            buf[idx * 3 + 2] = UInt8(Double(b) * level)
        }
        lightQueue.async { buf.withUnsafeBufferPointer { rz_push_frame($0.baseAddress) } }
        if !anyActive {
            // 最后一帧已是全黑,停表省 USB 流量。
            // Final frame is all-black; stop to save USB traffic.
            stopFade()
        }
    }

    private func stopFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
    }

    /// 清空逐键状态 / clear per-key state.
    private func clearKeyState() {
        for i in 0..<AppDelegate.cells {
            keyStart[i] = nil
            keyRGB[i] = (0, 0, 0)
        }
    }

    // MARK: - 拔插自动刷新 / auto-refresh on replug

    /// 重连后按当前模式重新点亮(由引擎的就绪回调调用)。
    /// Re-light according to the current mode (called by the engine's ready
    /// handler on device (re)connect).
    func reapplyCurrentMode() {
        switch mode {
        case .solid:
            applySolid()
        case .randomSteady:
            pushRandomFrame()
            startRandomCycle()  // 重连后续上 10 分钟换色 / keep cycling.
        case .clickPerKey:
            clearKeyState()
            lightQueue.async {
                rz_set_brightness(255)
                rz_push_solid(0, 0, 0)  // 黑帧待命 / dark, ready for keys.
            }
        case .off:
            lightQueue.async { rz_off() }
        }
    }

    // MARK: - 工具 / helpers

    private func rgb(_ c: NSColor) -> (UInt8, UInt8, UInt8) {
        let s = c.usingColorSpace(.sRGB) ?? c
        return (UInt8(s.redComponent * 255),
                UInt8(s.greenComponent * 255),
                UInt8(s.blueComponent * 255))
    }

    private func fmt(_ v: Double) -> String {
        return String(format: "%.1f", v)
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "需要「输入监控」权限 / Input Monitoring required"
        alert.informativeText =
            "请在 系统设置 → 隐私与安全性 → 输入监控 中勾选 RazerMenuBar," +
            "然后完全退出并重新打开本 App。\n\n" +
            "Enable RazerMenuBar under System Settings → Privacy & Security → " +
            "Input Monitoring, then fully quit and relaunch this app."
        alert.addButton(withTitle: "打开设置 / Open Settings")
        alert.addButton(withTitle: "稍后 / Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string:
                "x-apple.systempreferences:com.apple.preference.security?" +
                "Privacy_ListenEvent") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
