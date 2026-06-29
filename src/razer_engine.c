//
//  razer_engine.c — 灯光引擎(事件驱动热插拔)/ lighting engine, event-driven.
//
//  设计 / design:
//   * 唯一持久 IOHIDManager(g_mgr),注册 matching/removal 回调 + 调度到主
//     run loop → 设备插上/拔出由 IOKit 主动通知,无需轮询。
//   * 所有 g_dev 访问(打开/关闭/写入)都 marshal 到同一条串行队列 g_q;
//     回调在主线程触发后也 dispatch_async 到 g_q → 零竞态。
//   * 设备(重)就绪时回调 g_on_ready,App 据此重新应用当前模式(插拔自动刷新)。
//
//   * One persistent IOHIDManager with matching/removal callbacks scheduled on
//     the main run loop → plug/unplug is event-driven, no polling.
//   * Every g_dev access runs on one serial queue g_q; the (main-thread)
//     callbacks dispatch_async onto g_q too → race-free.
//   * On (re)connect g_on_ready fires so the app re-applies the current mode.
//

#include "razer_engine.h"

#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/hid/IOHIDKeys.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <stdio.h>

#include "razercommon.h"
#include "razerchromacommon.h"

#define RAZER_VID 0x1532
#define HUNTSMAN_TE_PID 0x0243

static IOHIDManagerRef g_mgr = NULL;
static IOHIDDeviceRef  g_dev = NULL;        /* 仅在 g_q 上访问 / g_q only */
static dispatch_queue_t g_q  = NULL;        /* 串行队列 / serial queue */
static void (*g_on_ready)(void) = NULL;     /* 设备就绪回调 / ready handler */

/* 整帧缓冲,便于按值捕获进 block / frame buffer for by-value block capture. */
typedef struct { unsigned char b[RZ_ROWS * RZ_COLS * 3]; } frame_t;

static dispatch_queue_t queue(void) {
    if (!g_q) {
        g_q = dispatch_queue_create("com.rhc.razermenubar.engine",
                                    DISPATCH_QUEUE_SERIAL);
    }
    return g_q;
}

/* 读取 IOHIDDevice 整型属性 / read an integer property. */
static int get_int_prop(IOHIDDeviceRef dev, CFStringRef key) {
    int value = -1;
    CFTypeRef ref = IOHIDDeviceGetProperty(dev, key);
    if (ref && CFGetTypeID(ref) == CFNumberGetTypeID()) {
        CFNumberGetValue((CFNumberRef)ref, kCFNumberIntType, &value);
    }
    return value;
}

/* === 以下 *_locked 函数只能在 g_q 上调用 / *_locked run on g_q only === */

/* 发一个 report;写失败=旧句柄失效→只丢弃设备(保留 manager 以便热插拔回调)。
 * Send one report; on failure drop only the device (keep the manager so the
 * hotplug callbacks keep working). */
static void send_locked(struct razer_report *r) {
    if (!g_dev) {
        return;
    }
    r->transaction_id.id = 0x3F;
    r->crc = razer_calculate_crc(r);
    IOReturn s = IOHIDDeviceSetReport(g_dev, kIOHIDReportTypeFeature, 0,
                                      (const uint8_t *)r,
                                      sizeof(struct razer_report));
    if (s != kIOReturnSuccess) {
        IOHIDDeviceClose(g_dev, kIOHIDOptionsTypeNone);
        CFRelease(g_dev);
        g_dev = NULL;
        return;
    }
    usleep(2000);  /* 命令间小延时 / small inter-command delay. */
}

static void brightness_locked(unsigned char value) {
    struct razer_report r =
        razer_chroma_extended_matrix_brightness(VARSTORE, BACKLIGHT_LED, value);
    send_locked(&r);
}

static void push_frame_locked(unsigned char frame[RZ_ROWS][RZ_COLS][3]) {
    for (int row = 0; row < RZ_ROWS; row++) {
        struct razer_report r = razer_chroma_extended_matrix_set_custom_frame(
            row, 0, RZ_COLS - 1, (unsigned char *)&frame[row][0][0]);
        send_locked(&r);
    }
    struct razer_report disp =
        razer_chroma_extended_matrix_effect_custom_frame();
    send_locked(&disp);
}

/* === IOKit 热插拔回调(在主 run loop 触发,工作 marshal 到 g_q)=== */

/* 设备插上:对每个匹配的 HID 接口触发一次,只取 90 字节灯光接口。
 * Device matched: fires per HID interface; adopt only the 90-byte one. */
static void on_match(void *ctx, IOReturn res, void *sender,
                     IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    CFRetain(dev);  /* 跨过 dispatch / survive into the async block */
    dispatch_async(queue(), ^{
        if (!g_dev) {
            int mf = get_int_prop(dev, CFSTR(kIOHIDMaxFeatureReportSizeKey));
            if (mf == 90 &&
                IOHIDDeviceOpen(dev, kIOHIDOptionsTypeNone) == kIOReturnSuccess) {
                CFRetain(dev);          /* g_dev 持有一次 / one ref for g_dev */
                g_dev = dev;
                fprintf(stderr, "[engine] device connected & opened\n");
                /* 进 DRIVER 模式 / enter DRIVER mode. */
                struct razer_report dm =
                    razer_chroma_standard_set_device_mode(0x03, 0x00);
                send_locked(&dm);
                if (g_on_ready) {
                    g_on_ready();
                }
            }
        }
        CFRelease(dev);
    });
}

/* 设备拔出:丢弃 g_dev(manager 继续存活等待重插)。
 * Device removed: drop g_dev (the manager stays alive for replug). */
static void on_remove(void *ctx, IOReturn res, void *sender,
                      IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    CFRetain(dev);
    dispatch_async(queue(), ^{
        if (g_dev == dev) {
            IOHIDDeviceClose(g_dev, kIOHIDOptionsTypeNone);
            CFRelease(g_dev);
            g_dev = NULL;
            fprintf(stderr, "[engine] device removed\n");
        }
        CFRelease(dev);
    });
}

/* === 公开 API / public API === */

void rz_set_reconnect_handler(void (*handler)(void)) {
    g_on_ready = handler;
}

bool rz_open(void) {
    __block bool managerOK = false;
    dispatch_sync(queue(), ^{
        if (g_mgr) { managerOK = true; return; }
        IOHIDManagerRef mgr =
            IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
        int vid = RAZER_VID, pid = HUNTSMAN_TE_PID;
        CFMutableDictionaryRef d = CFDictionaryCreateMutable(
            kCFAllocatorDefault, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFNumberRef v = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType,
                                       &vid);
        CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType,
                                       &pid);
        CFDictionarySetValue(d, CFSTR(kIOHIDVendorIDKey), v);
        CFDictionarySetValue(d, CFSTR(kIOHIDProductIDKey), p);
        CFRelease(v);
        CFRelease(p);
        IOHIDManagerSetDeviceMatching(mgr, d);
        CFRelease(d);

        IOHIDManagerRegisterDeviceMatchingCallback(mgr, on_match, NULL);
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, on_remove, NULL);
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(),
                                        kCFRunLoopDefaultMode);

        IOReturn r = IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone);
        fprintf(stderr, "[rz_open] IOHIDManagerOpen => 0x%08x %s\n", r,
                r == 0xe00002e2 ? "(NotPermitted=缺输入监控权限)" :
                r == 0 ? "(OK)" : "");
        if (r == kIOReturnSuccess) {
            g_mgr = mgr;
            managerOK = true;
        } else {
            CFRelease(mgr);
        }
    });
    return managerOK;
}

void rz_close(void) {
    dispatch_sync(queue(), ^{
        if (g_dev) {
            IOHIDDeviceClose(g_dev, kIOHIDOptionsTypeNone);
            CFRelease(g_dev);
            g_dev = NULL;
        }
        if (g_mgr) {
            IOHIDManagerUnscheduleFromRunLoop(g_mgr, CFRunLoopGetMain(),
                                              kCFRunLoopDefaultMode);
            IOHIDManagerClose(g_mgr, kIOHIDOptionsTypeNone);
            CFRelease(g_mgr);
            g_mgr = NULL;
        }
    });
}

void rz_set_brightness(unsigned char value) {
    dispatch_async(queue(), ^{ brightness_locked(value); });
}

void rz_push_solid(unsigned char r, unsigned char g, unsigned char b) {
    dispatch_async(queue(), ^{
        unsigned char frame[RZ_ROWS][RZ_COLS][3];
        for (int row = 0; row < RZ_ROWS; row++) {
            for (int c = 0; c < RZ_COLS; c++) {
                frame[row][c][0] = r;
                frame[row][c][1] = g;
                frame[row][c][2] = b;
            }
        }
        push_frame_locked(frame);
    });
}

void rz_push_frame(const unsigned char *rgb) {
    frame_t f;
    memcpy(f.b, rgb, sizeof(f.b));  /* 调用方缓冲只在本次有效,先拷贝 / copy now */
    dispatch_async(queue(), ^{
        unsigned char frame[RZ_ROWS][RZ_COLS][3];
        memcpy(frame, f.b, sizeof(frame));
        push_frame_locked(frame);
    });
}

void rz_push_random(void) {
    dispatch_async(queue(), ^{
        unsigned char frame[RZ_ROWS][RZ_COLS][3];
        for (int row = 0; row < RZ_ROWS; row++) {
            for (int c = 0; c < RZ_COLS; c++) {
                frame[row][c][0] = (unsigned char)arc4random_uniform(256);
                frame[row][c][1] = (unsigned char)arc4random_uniform(256);
                frame[row][c][2] = (unsigned char)arc4random_uniform(256);
            }
        }
        push_frame_locked(frame);
    });
}

void rz_off(void) {
    dispatch_async(queue(), ^{
        brightness_locked(0);
        struct razer_report none =
            razer_chroma_extended_matrix_effect_none(VARSTORE, BACKLIGHT_LED);
        send_locked(&none);
    });
}
