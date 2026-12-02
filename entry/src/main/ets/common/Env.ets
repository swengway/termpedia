import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 运行时环境判断：用于在主版本（6.x）与鸿蒙7（API 26）之间做能力降级，
 * 保证低版本设备调用 API 26 的沉浸光感属性时不崩溃。
 */
export class Env {
  static api26(): boolean {
    try {
      return deviceInfo.sdkApiVersion >= 26;
    } catch (err) {
      return false;
    }
  }
}
