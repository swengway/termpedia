import { AbilityConstant, UIAbility, Want, Configuration } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { CommandRepository } from '../data/CommandRepository';
import { SyncCenter } from '../common/SyncCenter';
import { AppSettings } from '../common/AppSettings';
import { AppContext } from '../common/AppContext';
import { Ui } from '../common/Ui';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onCreate');
    // 先按系统配置初始化外观/语言，再重置同步状态、开始数据库初始化
    AppSettings.init(this.context);
    AppContext.set(this.context);
    SyncCenter.reset();
    this.initDb();
  }

  onDestroy(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onWindowStageCreate');

    // 全屏布局：内容延伸到状态栏与底部导航栏下方，实现上下全屏；
    // 顶部内容由页面根据安全区 inset 自行下移，避免被状态栏遮挡
    windowStage.getMainWindowSync().setWindowLayoutFullScreen(true).catch(() => {});
    const dark = AppStorage.get<boolean>('isDark') ?? false;
    windowStage.getMainWindowSync().setWindowSystemBarProperties({
      statusBarColor: '#00000000', navigationBarColor: '#00000000',
      statusBarContentColor: dark ? '#FFFFFF' : '#000000'
    }).catch(() => {});

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'EntryAbility', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      // 窗口就绪后再铺主题底色，避免转场露出默认白底（过早调用会因 uiContent 未就绪而抛异常）
      try {
        windowStage.getMainWindowSync().setWindowBackgroundColor(Ui.colors(dark).bg);
      } catch (e) {
      }
      hilog.info(0x0000, 'EntryAbility', 'Succeeded in loading content');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onForeground');
  }

  // 系统深浅色 / 语言切换时同步到应用（仅“跟随系统”开启时改变深色模式）
  onConfigurationUpdate(newConfig: Configuration): void {
    AppSettings.onSystemConfigChanged(this.context);
  }

  onBackground(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onBackground');
  }

  private async initDb(): Promise<void> {
    try {
      await CommandRepository.instance.init(this.context);
      hilog.info(0x0000, 'EntryAbility', 'Database initialized');
    } catch (err) {
      hilog.error(0x0000, 'EntryAbility', 'Database init failed');
    }
  }
}