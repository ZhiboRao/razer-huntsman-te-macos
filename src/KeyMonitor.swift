//
//  KeyMonitor.swift — 全局按键监听(CGEventTap)/ global key-down monitor.
//
//  用于功能②"点击亮":每次按键回调 onKeyDown。需"输入监控"权限
//  (与灯光写入路径同一权限)。
//  Drives feature ②: invokes onKeyDown on every key press. Requires Input
//  Monitoring permission (the same grant used by the lighting write path).
//

import Cocoa
import CoreGraphics

/// 监听全局按键事件,把键码交给回调。
/// Listens for global key events and hands the keycode to a callback.
final class KeyMonitor {
    /// 按键回调,参数=macOS 虚拟键码(主线程)。
    /// key callback with the macOS virtual keycode (main thread).
    var onKeyDown: ((Int) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// 启动监听。成功(拿到权限)返回 true。
    /// Start monitoring. Returns true if the tap was created (permission OK).
    func start() -> Bool {
        if eventTap != nil {
            return true
        }
        // keyDown 捕获普通键;flagsChanged 捕获修饰键(Shift/⌘/⌥/⌃/Caps/Fn)。
        // keyDown for normal keys; flagsChanged for modifier keys.
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        // 回调是 C 函数指针,不能捕获 self;用 userInfo 传实例指针。
        // The callback is a C function pointer that cannot capture self;
        // pass the instance pointer via userInfo and reconstruct it.
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, _, event, refcon in
                if let refcon = refcon {
                    let monitor = Unmanaged<KeyMonitor>
                        .fromOpaque(refcon).takeUnretainedValue()
                    let code = Int(event.getIntegerValueField(
                        .keyboardEventKeycode))
                    DispatchQueue.main.async {
                        monitor.onKeyDown?(code)
                    }
                }
                // listenOnly:原样放行事件 / pass the event through unchanged.
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    /// 停止监听 / stop monitoring.
    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }
}
