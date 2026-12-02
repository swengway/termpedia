import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Env } from '../common/Env';
import { Haptic } from '../common/Haptic';
import { window, uiMaterial } from '@kit.ArkUI';
import { Command, emptyCommand } from '../model/Command';
import { HomePage } from '../components/HomePage';
import { ToolsPage } from '../components/ToolsPage';
import { FavoritesPage } from '../components/FavoritesPage';
import { SettingsPage } from '../components/SettingsPage';
import { CommandDetailPage } from '../components/CommandDetailPage';
import { CategoryDetailPage } from '../components/CategoryDetailPage';
import { SubcategoryPage } from '../components/SubcategoryPage';
import { PermissionToolPage } from '../components/PermissionToolPage';
import { TimestampToolPage } from '../components/TimestampToolPage';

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
  @Provide('selectedL1') selectedL1: string = '';
  @Provide('selectedL2') selectedL2: string = '';
  @Provide('favVersion') favVersion: number = 0;
  // 全局设置项（设置页可切换，全局共享）
  @StorageLink('lightSense') lightSense: boolean = true;
  @StorageLink('pressGlow') pressGlow: boolean = true;
  @StorageLink('vibrateOn') vibrateOn: boolean = true;
  @State currentTab: number = 0;
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  @State api26: boolean = false;

  private barItems: BarItem[] = [
    { zh: '首页', en: 'Home', icon: $r('sys.symbol.house') },
    { zh: '工具', en: 'Tools', icon: $r('sys.symbol.wrench_and_screwdriver') },
    { zh: '收藏', en: 'Favorites', icon: $r('sys.symbol.star') },
    { zh: '设置', en: 'Settings', icon: $r('sys.symbol.gearshape') }
  ];

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  aboutToAppear(): void {
    // 每次启动回到首页，并清空可能被系统恢复的深层导航
    this.currentTab = 0;
    this.pathStack.clear();
    this.api26 = Env.api26();
    AppStorage.setOrCreate('isDark', this.isDark);
    AppStorage.setOrCreate('lang', this.lang);
    AppStorage.setOrCreate('lightSense', this.lightSense);
    AppStorage.setOrCreate('pressGlow', this.pressGlow);
    AppStorage.setOrCreate('vibrateOn', this.vibrateOn);
    AppStorage.setOrCreate('topInset', this.topInset);
    AppStorage.setOrCreate('bottomInset', this.bottomInset);
    this.applySystemBar();
    this.computeInsets();
  }

  onThemeChanged(): void {
    this.applySystemBar();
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
      this.topInset = px2vp(sys.topRect.height);
      this.bottomInset = px2vp(sys.bottomRect.height);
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
      await win.setWindowSystemBarProperties({
        statusBarColor: c.bg,
        navigationBarColor: c.bg,
        statusBarContentColor: this.isDark ? '#FFFFFF' : '#000000'
      });
    } catch (err) {
      // 设置系统栏失败时忽略，不影响功能
    }
  }

  // 底部页签沉浸光感材质：开关关闭或非 API26 时返回空材质
  private tabMaterial(): uiMaterial.Material {
    if (!this.lightSense) {
      return uiMaterial.Material.empty;
    }
    try {
      return new uiMaterial.ImmersiveMaterial({});
    } catch (err) {
      return uiMaterial.Material.empty;
    }
  }

  build() {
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
            SettingsPage()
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
            SettingsPage()
          }.tabBar(this.TabItem(3, this.barItems[3]))
        }
        .barMode(BarMode.Fixed)
        .barHeight(60)
        .barBackgroundColor(this.colors().surface)
        .scrollable(false)
        .onChange((index: number) => { this.switchTab(index); })
      }
    }
    .hideTitleBar(true)
    .navDestination(this.PageMap)
    .backgroundColor(this.colors().bg)
  }

  private switchTab(index: number): void {
    if (index !== this.currentTab) {
      Haptic.tap();
    }
    this.currentTab = index;
  }

  @Builder
  PageMap(name: string) {
    if (name === 'CommandDetail') {
      CommandDetailPage()
    } else if (name === 'Subcategory') {
      SubcategoryPage()
    } else if (name === 'CategoryDetail') {
      CategoryDetailPage()
    } else if (name === 'PermissionTool') {
      PermissionToolPage()
    } else if (name === 'TimestampTool') {
      TimestampToolPage()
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
