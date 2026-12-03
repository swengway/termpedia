import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Env } from '../common/Env';
import { Haptic } from '../common/Haptic';
import { Ui } from '../common/Ui';
import { Effects } from '../common/Effects';
import { AppSettings } from '../common/AppSettings';
import { window, uiMaterial } from '@kit.ArkUI';
import { Command, emptyCommand } from '../model/Command';
import { HomePage } from '../components/HomePage';
import { ToolsPage } from '../components/ToolsPage';
import { FavoritesPage } from '../components/FavoritesPage';
import { AppDrawer } from '../components/AppDrawer';
import { EncyclopediaPage } from '../components/EncyclopediaPage';
import { PldbDetailPage } from '../components/PldbDetailPage';
import { CommandDetailPage } from '../components/CommandDetailPage';
import { PermissionToolPage } from '../components/PermissionToolPage';
import { TimestampToolPage } from '../components/TimestampToolPage';
import { HashToolPage } from '../components/HashToolPage';
import { PathToolPage } from '../components/PathToolPage';

interface BarItem {
  zh: string;
  en: string;
  icon: Resource;
}

@Entry
@Component
struct Index {
  @StorageLink('isDark') @Watch('onThemeChanged') isDark: boolean = false;
  @StorageLink('lang') lang: Lang = Lang.ZH;
  @Provide('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Provide('selectedCmd') selectedCmd: Command = emptyCommand();
  @Provide('favVersion') favVersion: number = 0;
  // 全局设置项（设置页可切换，全局共享）
  @StorageLink('lightSense') lightSense: boolean = true;
  @StorageLink('pressGlow') pressGlow: boolean = true;
  @StorageLink('vibrateOn') vibrateOn: boolean = true;
  @State currentTab: number = 0;
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  @State api26: boolean = false;
  // 命令数据后台增量同步状态（由 DbHelper 写入 AppStorage）
  @StorageLink('sync_running') syncRunning: boolean = false;
  @StorageLink('sync_done') @Watch('onSyncDone') syncDone: boolean = false;
  @StorageLink('sync_phase') syncPhase: number = 0;
  @StorageLink('sync_percent') syncPercent: number = 0;
  @StorageLink('sync_added') syncAdded: number = 0;
  @StorageLink('sync_total') syncTotal: number = 0;
  @StorageLink('sync_file') syncFile: number = 0;
  @StorageLink('sync_file_count') syncFileCount: number = 0;
  // 返回键拦截所需：侧边抽屉开关/内容视图，双击退出时间戳
  @StorageLink('drawerOpen') drawerOpen: boolean = false;
  @StorageLink('drawerView') drawerView: string = 'settings';
  private lastBackAt: number = 0;
  @State private syncHidden: boolean = true;

  private barItems: BarItem[] = [
    { zh: '首页', en: 'Home', icon: $r('sys.symbol.house') },
    { zh: '工具', en: 'Tools', icon: $r('sys.symbol.wrench_and_screwdriver') },
    { zh: '收藏', en: 'Favorites', icon: $r('sys.symbol.star') },
    { zh: '百科', en: 'Encyclopedia', icon: $r('sys.symbol.book') }
  ];

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  aboutToAppear(): void {
    // 每次启动回到首页，并清空可能被系统恢复的深层导航
    this.currentTab = 0;
    this.pathStack.clear();
    this.api26 = Env.api26();
    // 兜底初始化：正常流程已在 EntryAbility.onCreate 完成，这里保证预览器等场景也生效
    AppSettings.init(this.getUIContext().getHostContext());
    AppStorage.setOrCreate('topInset', this.topInset);
    AppStorage.setOrCreate('bottomInset', this.bottomInset);
    AppStorage.setOrCreate('drawerOpen', false);
    AppStorage.setOrCreate('drawerView', 'settings');
    this.applySystemBar();
    this.computeInsets();
    // 若同步在 UI 创建前已完成，也短暂展示一次“更新完成”，避免用户错过更新提示
    if (this.syncDone) {
      this.syncHidden = false;
      this.scheduleHideSyncTip();
    } else {
      this.syncHidden = true;
    }
  }

  onThemeChanged(): void {
    this.applySystemBar();
  }

  private scheduleHideSyncTip(): void {
    setTimeout(() => {
      this.syncHidden = true;
      AppStorage.setOrCreate('sync_done', false);
    }, 1200);
  }

  // 数据同步完成：短暂展示“更新完成”，随后自动收起
  onSyncDone(): void {
    if (this.syncDone) {
      this.syncHidden = false;
      this.scheduleHideSyncTip();
    }
  }

  // 系统返回键统一分发：
  // 1) 数据同步中：拦截返回，避免中途退出损坏数据
  // 2) 抽屉打开：日志页先返回设置页（上一级），其余直接收起抽屉
  // 3) 导航栈非空：交给 Navigation 默认出栈（返回上一页）
  // 4) tab 首页：2 秒内再按一次才退出，首次按提示“再按一次返回桌面”
  onBackPress(): boolean {
    if (this.syncRunning) {
      this.getUIContext().getPromptAction().showToast({
        message: this.lang === Lang.ZH ? '正在更新数据，请稍候…' : 'Updating data, please wait…'
      });
      return true;
    }
    if (this.drawerOpen) {
      if (this.drawerView === 'logs') {
        AppStorage.setOrCreate('drawerView', 'settings');
      } else {
        AppStorage.setOrCreate('drawerOpen', false);
      }
      return true;
    }
    if (this.pathStack.size() > 0) {
      return false;
    }
    const now: number = Date.now();
    if (now - this.lastBackAt < 2000) {
      return false;
    }
    this.lastBackAt = now;
    this.getUIContext().getPromptAction().showToast({
      message: this.lang === Lang.ZH ? '再按一次返回桌面' : 'Press back again to exit',
      duration: 2000
    });
    return true;
  }

  // 计算状态栏/底部安全区高度，并下发给各页面做顶部避让
  private async computeInsets(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined) {
        return;
      }
      const win = await window.getLastWindow(ctx);
      const sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      // 手势导航时 TYPE_SYSTEM 的 bottomRect 为 0，手势条区域在 TYPE_NAVIGATION_INDICATOR 中，取两者最大值
      const ind = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.topInset = px2vp(sys.topRect.height);
      this.bottomInset = px2vp(Math.max(sys.bottomRect.height, ind.bottomRect.height));
      AppStorage.setOrCreate('topInset', this.topInset);
      AppStorage.setOrCreate('bottomInset', this.bottomInset);
    } catch (err) {
      // 获取失败时保持 0，不影响功能
    }
  }

  // 让状态栏/导航栏背景与应用主题一致，图标颜色随深浅色切换
  private async applySystemBar(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined) {
        return;
      }
      const win = await window.getLastWindow(ctx);
      const c = this.colors();
      // 窗口底色跟随主题，避免切后台/转场瞬间露出默认白底
      win.setWindowBackgroundColor(c.bg);
      // 状态栏/导航栏用透明色：应用内靠 expandSafeArea 铺满，多任务/桌面时不残留不透明色带
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: this.isDark ? '#FFFFFF' : '#000000',
        navigationBarContentColor: this.isDark ? '#FFFFFF' : '#000000'
      });
    } catch (err) {
      // 设置系统栏失败时忽略，不影响功能
    }
  }

  // 底部页签沉浸光感材质：开关关闭时返回空材质
  private tabMaterial(): uiMaterial.Material {
    if (!this.lightSense) {
      return uiMaterial.Material.empty;
    }
    return Effects.immersive();
  }

  build() {
    Stack() {
      Navigation(this.pathStack) {
        if (this.api26) {
          Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
            TabContent() {
              HomePage()
            }.tabBar(this.TabItem(0, this.barItems[0]))

            TabContent() {
              ToolsPage()
            }.tabBar(this.TabItem(1, this.barItems[1]))

            TabContent() {
              FavoritesPage()
            }.tabBar(this.TabItem(2, this.barItems[2]))

            TabContent() {
              EncyclopediaPage()
            }.tabBar(this.TabItem(3, this.barItems[3]))
          }
          .barMode(BarMode.Fixed)
          .barHeight(60)
          .barOverlap(true)
          .barFloatingStyle({
            barBottomMargin: 12 + this.bottomInset,
            systemMaterial: this.tabMaterial()
          })
          .barBackgroundColor(this.lightSense ? Color.Transparent : this.colors().surface)
          .scrollable(false)
          .onChange((index: number) => { this.switchTab(index); })
          .backgroundColor(this.colors().bg)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        } else {
          Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
            TabContent() {
              HomePage()
            }.tabBar(this.TabItem(0, this.barItems[0]))

            TabContent() {
              ToolsPage()
            }.tabBar(this.TabItem(1, this.barItems[1]))

            TabContent() {
              FavoritesPage()
            }.tabBar(this.TabItem(2, this.barItems[2]))

            TabContent() {
              EncyclopediaPage()
            }.tabBar(this.TabItem(3, this.barItems[3]))
          }
          .barMode(BarMode.Fixed)
          .barHeight(60)
          .barBackgroundColor(this.colors().surface)
          .scrollable(false)
          .onChange((index: number) => { this.switchTab(index); })
          .backgroundColor(this.colors().bg)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        }
      }
      .hideTitleBar(true)
      .navDestination(this.PageMap)
      .backgroundColor(this.colors().bg)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      // 侧边设置抽屉：覆盖在页面与页签之上
      AppDrawer()

      if (this.syncRunning || (this.syncDone && !this.syncHidden)) {
        this.SyncOverlay()
      }
    }
    .width('100%').height('100%')
  }

  private switchTab(index: number): void {
    if (index !== this.currentTab) {
      Haptic.tap();
    }
    this.currentTab = index;
  }

  private syncTitle(): string {
    if (this.syncDone) {
      return this.lang === Lang.ZH ? '命令数据已更新' : 'Command data updated';
    }
    return this.lang === Lang.ZH ? '正在更新命令数据' : 'Updating command data';
  }

  // phase: 1 读取 / 2 解析 / 3 写入 / 4 完成
  private syncStage(): string {
    if (this.syncDone || this.syncPhase === 4) {
      return this.lang === Lang.ZH ? '全部命令已写入本地' : 'All commands saved locally';
    }
    const filePart = this.syncFileCount > 1
      ? (this.lang === Lang.ZH
        ? `（${this.syncFile}/${this.syncFileCount}）`
        : ` (${this.syncFile}/${this.syncFileCount})`)
      : '';
    if (this.syncPhase === 1) {
      return (this.lang === Lang.ZH ? '正在读取数据文件' : 'Reading data files') + filePart + '…';
    }
    if (this.syncPhase === 2) {
      return (this.lang === Lang.ZH ? '正在解析命令数据' : 'Parsing command data') + filePart + '…';
    }
    if (this.syncPhase === 3) {
      return (this.lang === Lang.ZH ? '正在写入新增命令' : 'Writing new commands') + filePart + '…';
    }
    return this.lang === Lang.ZH ? '正在准备…' : 'Preparing…';
  }

  @Builder
  SyncOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩层拦截触摸，避免更新过程中误操作
      Column()
        .width('100%').height('100%')
        .backgroundColor(Ui.a('#000000', this.isDark ? 0.55 : 0.40))
        .onClick(() => {})

      Column({ space: 12 }) {
        Stack() {
          if (this.syncDone) {
            Text('✓')
              .fontSize(26).fontWeight(FontWeight.Bold).fontColor('#22C55E')
          } else {
            LoadingProgress()
              .width(34).height(34).color(this.colors().accent)
          }
        }
        .width(56).height(56).borderRadius(18)
        .backgroundColor(this.syncDone
          ? Ui.a('#22C55E', 0.14)
          : this.colors().accentSoft)

        Text(this.syncTitle())
          .fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
          .textAlign(TextAlign.Center)

        Text(this.syncStage())
          .fontSize(13).fontColor(this.colors().text3)
          .textAlign(TextAlign.Center).maxLines(2)

        Progress({
          value: this.syncPercent,
          total: 100,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(8)
          .color(this.syncDone ? '#22C55E' : this.colors().accent)
          .backgroundColor(this.colors().surface2)
          .style({ strokeWidth: 8, enableSmoothEffect: true })

        Row() {
          Text(`${Math.round(this.syncPercent)}%`)
            .fontSize(12).fontColor(this.colors().text3).fontFamily('monospace')
          Blank()
          if ((this.syncPhase === 3 || this.syncDone) && this.syncAdded > 0) {
            Text(this.lang === Lang.ZH
              ? `新增 ${this.syncAdded} 条`
              : `+${this.syncAdded} new`)
              .fontSize(12).fontColor(this.colors().accent)
          }
        }
        .width('100%')

        Text(this.syncDone
          ? (this.lang === Lang.ZH ? '即将进入应用…' : 'Launching…')
          : (this.lang === Lang.ZH
            ? '全离线增量更新 · 请勿退出应用'
            : 'Offline incremental update · Do not exit'))
          .fontSize(11.5).fontColor(this.colors().text3)
          .textAlign(TextAlign.Center)
      }
      .width('80%')
      .constraintSize({ maxWidth: 360 })
      .padding(22)
      .backgroundColor(this.colors().surface)
      .borderRadius(24)
      .border({ width: 1, color: this.colors().border })
      .shadow({
        radius: 30,
        color: Ui.a('#000000', this.isDark ? 0.55 : 0.18),
        offsetX: 0, offsetY: 12
      })
    }
    .width('100%').height('100%')
    .zIndex(999)
  }

  @Builder
  PageMap(name: string) {
    if (name === 'CommandDetail') {
      CommandDetailPage()
    } else if (name === 'PermissionTool') {
      PermissionToolPage()
    } else if (name === 'TimestampTool') {
      TimestampToolPage()
    } else if (name === 'HashTool') {
      HashToolPage()
    } else if (name === 'PathTool') {
      PathToolPage()
    } else if (name === 'PldbDetail') {
      PldbDetailPage()
    }
  }

  @Builder
  TabItem(index: number, item: BarItem) {
    Column({ space: 4 }) {
      SymbolGlyph(item.icon)
        .fontSize(22)
        .fontColor([this.currentTab === index ? this.colors().accent : this.colors().text3])
      Text(this.lang === Lang.ZH ? item.zh : item.en)
        .fontSize(10.5)
        .fontColor(this.currentTab === index ? this.colors().accent : this.colors().text3)
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
  }
}
