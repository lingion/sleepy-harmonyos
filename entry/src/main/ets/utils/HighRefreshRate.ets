/**
 * HighRefreshRate — 高刷新率(流畅优先)
 *
 * 对齐 Android util/HighRefreshRate.kt (用户 2026-09-04 指令: 能上高刷就上高刷)。
 *
 * Android 的做法:
 *   app 不表态时 SurfaceFlinger 默认投 60Hz 票(省电逻辑), 120Hz 屏上动画只有 60 帧。
 *   Android 用窗口级 preferredDisplayModeId 把刷率钉到屏幕支持的最高档 —
 *   比 preferredRefreshRate(软请求常被忽略)可靠。
 *   关闭开关后清掉 preferredDisplayModeId, 交回系统省电调度。
 *
 * 鸿蒙端的对应:
 *   SDK 里没有 window.setPreferredRefreshRate / preferredDisplayModeId
 *   (已 grep 整个 openharmony + hms 的 ets/api 与 ets/component 目录, 零命中)。
 *   鸿蒙的原生做法是 displaySync.setExpectedFrameRateRange —
 *   它给渲染管线声明期望的绘制帧率区间, 系统据此选档。
 *   不调用时默认区间是 60(SDK 文档原文: "If the function isn't be called.
 *   The DisplaySync's minimum/maximum/expected rate default value is 60")。
 *   所以关闭开关 = 声明 {min: 60, max: 60, expected: 60} 交回系统调度,
 *   而不是"不设"(不设也是 60, 但显式声明语义更清楚)。
 *
 * 取屏幕支持的最高档:
 *   display.getDefaultDisplaySync() → Display.refreshRate 是当前档位;
 *   Display.supportedRefreshRates (API 20+) 是屏幕支持的全部档位。
 *   取 supportedRefreshRates 的最大值; 拿不到就退回当前 refreshRate。
 *
 * 平台差异(必须如实说明, 不能假装等价):
 *   Android 钉的是"物理显示模式", 整屏所有绘制都按最高档走。
 *   鸿蒙的 displaySync 声明的是"渲染管线期望帧率", 实际生效档位仍由系统调度决定,
 *   且只对声明之后开始的绘制生效。所以效果接近但不等价 ——
 *   这一点在设置项副标题里说明, 不夸大。
 */
import { display } from '@kit.ArkUI';
import { displaySync } from '@kit.ArkGraphics2D';
import { BusinessError } from '@kit.BasicServicesKit';

/** 关闭开关时声明的档位 — 与系统默认(60)一致, 交回省电调度 */
const DEFAULT_RATE: number = 60;

/** 应用级 DisplaySync 实例 — 全局一份, 反复开关时不重复建 */
let displaySyncInstance: displaySync.DisplaySync | null = null;

function sync(): displaySync.DisplaySync | null {
  if (displaySyncInstance === null) {
    try {
      displaySyncInstance = displaySync.create();
    } catch (e) {
      console.error('HighRefreshRate: displaySync.create failed', e);
      return null;
    }
  }
  return displaySyncInstance;
}

/** 屏幕支持的最高刷率(Hz); 取不到时返回 0 */
export function maxSupportedRefreshRate(): number {
  try {
    const d = display.getDefaultDisplaySync();
    const supported = d.supportedRefreshRates;
    if (supported !== undefined && supported.length > 0) {
      let max = supported[0];
      for (const rate of supported) {
        if (rate > max) {
          max = rate;
        }
      }
      return max;
    }
    // 老设备没有 supportedRefreshRates — 用当前档位兜底
    return d.refreshRate;
  } catch (e) {
    console.error('HighRefreshRate: getDefaultDisplaySync failed', e);
    return 0;
  }
}

/**
 * 按开关状态应用。
 * 返回实际声明的帧率(Hz, 0 = 不可用)。
 */
export function applyHighRefreshRate(enabled: boolean): number {
  const ds = sync();
  if (ds === null) {
    return 0;
  }
  try {
    if (!enabled) {
      // 交回系统省电调度 — 显式声明默认档
      const range: ExpectedFrameRateRange = {
        min: DEFAULT_RATE,
        max: DEFAULT_RATE,
        expected: DEFAULT_RATE
      };
      ds.setExpectedFrameRateRange(range);
      return DEFAULT_RATE;
    }
    const target = maxSupportedRefreshRate();
    if (target <= 0) {
      return 0;
    }
    const range: ExpectedFrameRateRange = {
      min: target,
      max: target,
      expected: target
    };
    ds.setExpectedFrameRateRange(range);
    return target;
  } catch (e) {
    const err = e as BusinessError;
    console.error(`HighRefreshRate: setExpectedFrameRateRange failed ${err.code} ${err.message}`);
    return 0;
  }
}
