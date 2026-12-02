import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { Lang } from './Theme';

interface SystemConfig {
  dark: boolean;
  lang: Lang;
}

/**
 * 应用外观 / 语言的初始状态。
 *
 * 约定：
 * - 深色模式默认「跟随系统」（followSystemTheme = true）；
 * - 界面语言默认跟随系统语言（仅支持中/英，其他语言回落英文）；
 * - 沉浸光感、按压光效、震动反馈默认开启。
 *
 * 每次冷启动都会重新按系统配置初始化，随后用户可在设置页临时修改。
 */
export class AppSettings {
  static init(context: common.Context | undefined): void {
    const cfg = AppSettings.readSystem(context);
    AppStorage.setOrCreate('systemDark', cfg.dark);
    if (!AppStorage.has('followSystemTheme')) {
      AppStorage.setOrCreate('followSystemTheme', true);
    }
    if (!AppStorage.has('lightSense')) {
      AppStorage.setOrCreate('lightSense', true);
    }
    if (!AppStorage.has('pressGlow')) {
      AppStorage.setOrCreate('pressGlow', true);
    }
    if (!AppStorage.has('vibrateOn')) {
      AppStorage.setOrCreate('vibrateOn', true);
    }
    if (!AppStorage.has('lang')) {
      AppStorage.setOrCreate('lang', cfg.lang);
    }
    // 跟随系统时，深色模式取系统实际值；关闭跟随后保留用户当前选择
    const follow = AppStorage.get<boolean>('followSystemTheme');
    if (follow !== false) {
      AppStorage.setOrCreate('isDark', cfg.dark);
    }
  }

  /** 系统深浅色/语言变化时由 UIAbility 回调触发 */
  static onSystemConfigChanged(context: common.Context | undefined): void {
    const cfg = AppSettings.readSystem(context);
    AppStorage.setOrCreate('systemDark', cfg.dark);
    const follow = AppStorage.get<boolean>('followSystemTheme');
    if (follow !== false) {
      AppStorage.setOrCreate('isDark', cfg.dark);
    }
  }

  private static readSystem(context: common.Context | undefined): SystemConfig {
    let dark = false;
    let lang = Lang.ZH;
    if (context !== undefined) {
      try {
        const cfg = context.resourceManager.getConfigurationSync();
        dark = cfg.colorMode === resourceManager.ColorMode.DARK;
        const locale = cfg.locale === undefined ? '' : cfg.locale.toLowerCase();
        lang = locale.startsWith('zh') ? Lang.ZH : Lang.EN;
      } catch (err) {
        dark = false;
        lang = Lang.ZH;
      }
    }
    return { dark: dark, lang: lang };
  }
}
