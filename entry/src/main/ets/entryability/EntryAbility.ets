import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { CommandRepository } from '../data/CommandRepository';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onCreate');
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
    windowStage.getMainWindowSync().setWindowSystemBarProperties({
      statusBarColor: '#00000000', navigationBarColor: '#00000000',
      statusBarContentColor: '#000000'
    }).catch(() => {});

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'EntryAbility', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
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