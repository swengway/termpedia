import { AbilityConstant, UIAbility, Want, Configuration } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { CommandRepository } from '../data/CommandRepository';
import { DbHelper } from '../data/DbHelper';
import { UserStore } from '../data/UserStore';
import { AppSettings } from '../common/AppSettings';
import { AppContext } from '../common/AppContext';
import { Ui } from '../common/Ui';
import { Logger } from '../common/Logger';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onCreate');
    // 先按系统配置初始化外观/语言，再开始数据库初始化
    AppSettings.init(this.context);
    AppContext.set(this.context);
    // 文件日志：结构化写入应用沙箱，可在设置侧栏查看
    Logger.init(this.context);
    Logger.info('App', '应用启动 onCreate', 'App started onCreate');
    this.initDb();
  }

  onDestroy(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onDestroy');
    Logger.info('App', '应用退出 onDestroy', 'App exited onDestroy');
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
        Logger.error('App', `加载主页面失败：${JSON.stringify(err)}`,
          `Failed to load main page: ${JSON.stringify(err)}`);
        return;
      }
      // 窗口就绪后再铺主题底色，避免转场露出默认白底（过早调用会因 uiContent 未就绪而抛异常）
      try {
        windowStage.getMainWindowSync().setWindowBackgroundColor(Ui.colors(dark).bg);
      } catch (e) {
      }
      hilog.info(0x0000, 'EntryAbility', 'Succeeded in loading content');
      Logger.info('App', '主页面加载完成', 'Main page loaded');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onForeground');
    Logger.info('App', '应用回到前台', 'App returned to foreground');
  }

  // 系统深浅色 / 语言切换时同步到应用（仅“跟随系统”开启时改变深色模式）
  onConfigurationUpdate(newConfig: Configuration): void {
    AppSettings.onSystemConfigChanged(this.context);
  }

  onBackground(): void {
    hilog.info(0x0000, 'EntryAbility', '%{public}s', 'Ability onBackground');
    Logger.info('App', '应用进入后台', 'App entered background');
  }

  private async initDb(): Promise<void> {
    // 预置库：指纹一致时零拷贝，直接打开；不一致整库拷贝后打开
    try {
      const t0: number = Date.now();
      await DbHelper.instance.init(this.context);
      hilog.info(0x0000, 'EntryAbility', 'Database initialized in %{public}d ms', Date.now() - t0);
      Logger.info('Db', `预置数据库就绪（${Date.now() - t0}ms）`, `Seed database ready (${Date.now() - t0}ms)`);
    } catch (err) {
      hilog.error(0x0000, 'EntryAbility', 'Database init failed');
      Logger.error('Db', '预置数据库初始化失败', 'Seed database init failed');
    }
    // 用户数据（收藏/搜索历史）与命令库打开
    try {
      await UserStore.instance.init(this.context);
      await CommandRepository.instance.init(this.context);
      hilog.info(0x0000, 'EntryAbility', 'UserStore & commands initialized');
      Logger.info('Db', '用户数据与命令库初始化完成', 'UserStore & commands initialized');
    } catch (err) {
      hilog.error(0x0000, 'EntryAbility', 'UserStore/commands init failed');
      Logger.error('Db', '用户数据或命令库初始化失败', 'UserStore/commands init failed');
    }
  }
}