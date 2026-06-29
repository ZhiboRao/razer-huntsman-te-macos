//
//  razer_engine.h — 对 Swift 暴露的灯光引擎 C API(简单类型,无 razer 内部结构)
//  Lighting-engine C API exposed to Swift (simple types only, no internal structs).
//
//  实现复用 librazermacos 的 report 构造 + CRC,写入走已验证的 IOHID 路径:
//  IOHIDDeviceSetReport(Feature, 90B) → USB iface 2,DRIVER 模式 + custom frame。
//  Implementation reuses librazermacos report construction + CRC; writes go
//  through the proven IOHID path (Feature SetReport to USB iface 2, DRIVER
//  mode + custom matrix frame).
//

#ifndef RAZER_ENGINE_H
#define RAZER_ENGINE_H

#include <stdbool.h>

/* Huntsman TE 矩阵尺寸 / matrix dimensions. */
#define RZ_ROWS 6
#define RZ_COLS 18

/* 打开灯光接口并进 DRIVER 模式。失败(多半=缺"输入监控"权限)返回 false。
 * Open the lighting interface and enter DRIVER mode. Returns false on
 * failure (usually missing Input Monitoring permission). */
bool rz_open(void);

/* 关闭设备句柄 / close the device handle. */
void rz_close(void);

/* 注册"设备(重)就绪"回调:设备插上并打开成功后触发(在引擎内部队列上)。
 * App 用它在插拔/换 hub 后自动重新应用当前模式。传 NULL 取消。
 * Register a "device (re)ready" handler, fired (on the engine's queue) once a
 * device is connected and opened. The app uses it to auto-reapply the current
 * mode after replug / hub change. Pass NULL to clear. */
void rz_set_reconnect_handler(void (*handler)(void));

/* 设硬件全局亮度 0-255(作用于当前显示帧)/ set hardware brightness 0-255. */
void rz_set_brightness(unsigned char value);

/* 整盘填单色并显示 / fill the whole keyboard with one color and display. */
void rz_push_solid(unsigned char r, unsigned char g, unsigned char b);

/* 推任意一帧并显示 / push an arbitrary frame and display it.
 * rgb 为行主序 RZ_ROWS×RZ_COLS×3 字节(共 324)。
 * rgb is row-major RZ_ROWS×RZ_COLS×3 bytes (324 total). */
void rz_push_frame(const unsigned char *rgb);

/* 每键各自随机色并显示 / fill each key with a random color and display. */
void rz_push_random(void);

/* 全部关闭(亮度 0 + effect none)/ turn everything off. */
void rz_off(void);

#endif  /* RAZER_ENGINE_H */
