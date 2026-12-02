import { common } from '@kit.AbilityKit';

/**
 * 全局持有 UIAbilityContext。
 *
 * 页面侧 getUIContext().getHostContext() 只返回基类 Context，
 * 无法调用 openLink 等仅在 UIAbilityContext 上声明的接口，
 * 因此在 EntryAbility.onCreate 时注入一次，全局只读。
 */
export class AppContext {
  private static ctx: common.UIAbilityContext | null = null;

  static set(context: common.UIAbilityContext): void {
    AppContext.ctx = context;
  }

  static get(): common.UIAbilityContext | null {
    return AppContext.ctx;
  }
}
