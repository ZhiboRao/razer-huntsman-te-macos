//
//  KeyMap.swift — macOS 虚拟键码 → Huntsman TE 矩阵坐标 (行, 列)
//  macOS virtual keycode → Huntsman TE matrix coordinate (row, col).
//
//  坐标取自 razer-macos 的 ripple KEY_MAPPING(已用 `razerctl cell 3 2`==A
//  现场校准:ripple 的 (行,列) 与本工程 custom frame 寻址一致)。Huntsman TE
//  是 TKL 无小键盘,物理键全在列 0-17;ripple 表里列 18-21 的小键盘项已剔除。
//  Coordinates come from razer-macos's ripple KEY_MAPPING (validated live with
//  `razerctl cell 3 2` == A). The TE is tenkeyless, so all physical keys live
//  in columns 0-17; ripple's numpad entries (cols 18-21) are dropped.
//
//  注意:修饰键(Shift/Ctrl/⌘/⌥/Caps/Fn)走 flagsChanged 事件,KeyMonitor 已
//  一并监听。Note: modifier keys arrive via flagsChanged (also monitored).
//

enum KeyMap {
    /// 键码 → (row, col)。缺失的键(如某些 PC 专用键)不点亮。
    /// keycode → (row, col); unmapped keys simply don't light.
    static let table: [Int: (Int, Int)] = [
        // 第 0 行:Esc / F1–F12 / PrtSc ScrLk Pause(后三者多映射为 F13–F15)
        53: (0, 1),
        122: (0, 3), 120: (0, 4), 99: (0, 5), 118: (0, 6),
        96: (0, 7), 97: (0, 8), 98: (0, 9), 100: (0, 10),
        101: (0, 11), 109: (0, 12), 103: (0, 13), 111: (0, 14),
        105: (0, 15), 107: (0, 16), 113: (0, 17),

        // 第 1 行:` 1 2 3 4 5 6 7 8 9 0 - = ⌫  Ins Home PgUp
        50: (1, 1),
        18: (1, 2), 19: (1, 3), 20: (1, 4), 21: (1, 5), 23: (1, 6),
        22: (1, 7), 26: (1, 8), 28: (1, 9), 25: (1, 10), 29: (1, 11),
        27: (1, 12), 24: (1, 13), 51: (1, 14),
        114: (1, 15), 115: (1, 16), 116: (1, 17),

        // 第 2 行:Tab Q W E R T Y U I O P [ ] \  Del End PgDn
        48: (2, 1),
        12: (2, 2), 13: (2, 3), 14: (2, 4), 15: (2, 5), 17: (2, 6),
        16: (2, 7), 32: (2, 8), 34: (2, 9), 31: (2, 10), 35: (2, 11),
        33: (2, 12), 30: (2, 13), 42: (2, 14),
        117: (2, 15), 119: (2, 16), 121: (2, 17),

        // 第 3 行:Caps A S D F G H J K L ; ' ↵
        57: (3, 1),
        0: (3, 2), 1: (3, 3), 2: (3, 4), 3: (3, 5), 5: (3, 6),
        4: (3, 7), 38: (3, 8), 40: (3, 9), 37: (3, 10), 41: (3, 11),
        39: (3, 12), 36: (3, 14),

        // 第 4 行:⇧L Z X C V B N M , . / ⇧R  ↑
        56: (4, 1),
        6: (4, 3), 7: (4, 4), 8: (4, 5), 9: (4, 6), 11: (4, 7),
        45: (4, 8), 46: (4, 9), 43: (4, 10), 47: (4, 11), 44: (4, 12),
        60: (4, 14), 126: (4, 16),

        // 第 5 行:⌃L ⌘L ⌥L Space ⌥R Fn ⌃R  ← ↓ →
        59: (5, 1), 55: (5, 2), 58: (5, 3), 49: (5, 7),
        61: (5, 11), 63: (5, 13), 62: (5, 14),
        123: (5, 15), 125: (5, 16), 124: (5, 17),
    ]
}
