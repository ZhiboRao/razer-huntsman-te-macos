//
//  main.swift — 程序入口 / app entry point.
//
//  纯代码启动菜单栏 App(无 .xib / .storyboard);.accessory 策略 = 只在菜单栏,
//  不显示 Dock 图标。
//  Code-only launch of the menu-bar app (no nib/storyboard); the .accessory
//  policy keeps it in the menu bar with no Dock icon.
//

import Cocoa

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
