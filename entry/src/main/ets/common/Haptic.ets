import { vibrator } from '@kit.SensorServiceKit';

/**
 * 触感反馈：受设置项「震动反馈」(AppStorage: vibrateOn) 控制。
 * 默认开启；仅做极短轻触反馈，失败静默（如设备不支持马达）。
 */
export class Haptic {
  static tap(): void {
    const on = AppStorage.get<boolean>('vibrateOn');
    if (on === false) {
      return;
    }
    try {
      vibrator.startVibration(
        { type: 'time', duration: 12 },
        { id: 0, usage: 'touch' }
      ).catch(() => {});
    } catch (err) {
      // 不支持振动的设备直接忽略
    }
  }
}
