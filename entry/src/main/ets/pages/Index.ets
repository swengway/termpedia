import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Haptic } from '../common/Haptic';
import { Ui } from '../common/Ui';
import { Logger } from '../common/Logger';
import { AppSettings } from '../common/AppSettings';
import { window, display, curves } from '@kit.ArkUI';
import { Command, emptyCommand } from '../model/Command';
import { HomePage } from '../components/HomePage';
import { ToolsPage } from '../components/ToolsPage';
import { FavoritesPage } from '../components/FavoritesPage';
import { AppDrawer, MenuButton } from '../components/AppDrawer';
import { HomeMenuRow } from '../components/HomeMenuRow';
import { MorphTabBar } from '../components/MorphTabBar';
import { EncyclopediaPage } from '../components/EncyclopediaPage';
import { RecommendFeedPage } from '../components/RecommendFeedPage';
import { SearchPage } from '../components/SearchPage';
import { PldbDetailPage } from '../components/PldbDetailPage';
import { CommandDetailPage } from '../components/CommandDetailPage';
import { OhosPage } from '../components/OhosPage';
import { OhosKitPage } from '../components/OhosKitPage';
import { OhosDocPage } from '../components/OhosDocPage';
import { FastapiPage } from '../components/FastapiPage';
import { FastapiDocPage } from '../components/FastapiDocPage';
import { SpringBootPage } from '../components/SpringBootPage';
import { SpringDocPage } from '../components/SpringDocPage';
import { SpringPropsPage } from '../components/SpringPropsPage';
import { AboutPage } from '../components/AboutPage';
import { PermissionToolPage } from '../components/PermissionToolPage';
import { TimestampToolPage } from '../components/TimestampToolPage';
import { HashToolPage } from '../components/HashToolPage';
import { PathToolPage } from '../components/PathToolPage';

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
  // 底部形态栏当前页签：0 = 首页, 1 = 工具, 2 = 收藏（MorphTabBar 点按切换）
  @StorageLink('currentTab') @Watch('onTabChanged') currentTab: number = 0;
  // 首页顶部菜单当前选中板块：0 = 推荐（默认）, 1 = 百科, 2 = Linux 命令, 3 = OpenHarmony API, 4 = FastAPI 文档, 5 = Spring Boot 文档
  @StorageLink('homeSection') @Watch('onSectionChanged') homeSection: number = 0;
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  // 返回键拦截所需：侧边抽屉开关，双击退出时间戳
  @StorageLink('drawerOpen') drawerOpen: boolean = false;
  private lastBackAt: number = 0;
  // 横滑切换板块：屏幕宽度（vp）用于甄别边缘的系统返回手势
  private screenWidth: number = 0;
  private swipeStartX: number = -1;
  private swipeFromEdge: boolean = false;
  // 未钳制的原始横滑位移：用于最左板块继续右滑时判断是否唤醒侧边抽屉
  private swipeRawDx: number = 0;
  // 横滑跟手偏移（vp）：两页常驻，靠平移 + 淡入淡出切换，不重新加载页面
  @State private dragOffset: number = 0;

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  aboutToAppear(): void {
    // 每次启动回到首页，并清空可能被系统恢复的深层导航
    this.currentTab = 0;
    // 每次启动回到「推荐」板块
    this.homeSection = 0;
    this.pathStack.clear();
    // 导航拦截：集中记录每次页面跳转/返回（结构化日志，日志查看页可见）
    this.pathStack.setInterception({
      willShow: (from: NavDestinationContext | 'navBar', to: NavDestinationContext | 'navBar') => {
        this.logNavSwitch(from, to);
      }
    });
    // 兜底初始化：正常流程已在 EntryAbility.onCreate 完成，这里保证预览器等场景也生效
    AppSettings.init(this.getUIContext().getHostContext());
    AppStorage.setOrCreate('topInset', this.topInset);
    AppStorage.setOrCreate('bottomInset', this.bottomInset);
    // 底部安全避让基线：固定控件离物理底边至少 28vp（safeBottom）；
    // tabListTail = Tab 内列表滚动到底需额外预留的尾部高度（形态浮动栏 + 底边距 + 间隙）
    AppStorage.setOrCreate('safeBottom', Math.max(28, this.bottomInset));
    AppStorage.setOrCreate('tabListTail', Math.max(28, 12 + this.bottomInset) + 68);
    // 底部形态栏联动：激活滚动页 id / 深滚收起形态 / 返回顶部广播
    AppStorage.setOrCreate('backTopMode', false);
    AppStorage.setOrCreate('backTopTick', 0);
    this.publishActiveList();
    AppStorage.setOrCreate('drawerOpen', false);
    AppStorage.setOrCreate('drawerView', 'settings');
    this.applySystemBar();
    this.computeInsets();
    this.screenWidth = this.getUIContext().px2vp(display.getDefaultDisplaySync().width);
  }

  onThemeChanged(): void {
    this.applySystemBar();
  }

  // 系统返回键统一分发：
  // 1) 抽屉打开：直接收起抽屉，回到打开它的上一级入口（菜单/边缘唤醒/关于页）
  // 2) 导航栈非空：交给 Navigation 默认出栈（返回上一页）
  // 3) tab 首页：2 秒内再按一次才退出，首次按提示“再按一次返回桌面”
  onBackPress(): boolean {
    if (this.drawerOpen) {
      AppStorage.setOrCreate('drawerOpen', false);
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
      AppStorage.setOrCreate('safeBottom', Math.max(28, this.bottomInset));
      AppStorage.setOrCreate('tabListTail', Math.max(28, 12 + this.bottomInset) + 68);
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

  build() {
    Stack() {
      Navigation(this.pathStack) {
        Stack({ alignContent: Alignment.Bottom }) {
          Stack() {
            this.HomeSectionContent()
          }
          .width('100%').height('100%')
          .visibility(this.currentTab === 0 ? Visibility.Visible : Visibility.None)
          .transition(TransitionEffect.OPACITY
            .animation({ duration: 160, curve: Curve.Friction }))

          Stack() {
            ToolsPage()
          }
          .width('100%').height('100%')
          .visibility(this.currentTab === 1 ? Visibility.Visible : Visibility.None)
          .transition(TransitionEffect.OPACITY
            .animation({ duration: 160, curve: Curve.Friction }))

          Stack() {
            FavoritesPage()
          }
          .width('100%').height('100%')
          .visibility(this.currentTab === 2 ? Visibility.Visible : Visibility.None)
          .transition(TransitionEffect.OPACITY
            .animation({ duration: 160, curve: Curve.Friction }))

          // 底部形态可变浮动栏：展开三页签，当前页深滚收缩为返回顶部箭头
          MorphTabBar()
        }
        .width('100%').height('100%')
      }
      .hideTitleBar(true)
      .navDestination(this.PageMap)
      .backgroundColor(this.colors().bg)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      // 侧边设置抽屉：覆盖在页面与页签之上
      AppDrawer()
    }
    .width('100%').height('100%')
  }

  // 当前激活的滚动页 id：底部形态栏的收起/返回顶部由它决定作用对象。
  // 首页四板块 + 工具页 + 收藏页各持一个 listId，滚动深度只驱动激活页对应的形态
  private publishActiveList(): void {
    let id: string = 'home';
    if (this.currentTab === 0) {
      if (this.homeSection === 0) {
        id = 'recommend';
      } else if (this.homeSection === 1) {
        id = 'ency';
      } else if (this.homeSection === 3) {
        id = 'ohos';
      } else if (this.homeSection === 4) {
        id = 'fastapi';
      } else if (this.homeSection === 5) {
        id = 'spring';
      }
    } else if (this.currentTab === 1) {
      id = 'tools';
    } else if (this.currentTab === 2) {
      id = 'fav';
    }
    AppStorage.setOrCreate('activeListId', id);
  }

  private onTabChanged(): void {
    const zhTabs: string[] = ['首页', '工具', '收藏'];
    const enTabs: string[] = ['Home', 'Tools', 'Favorites'];
    if (this.currentTab >= 0 && this.currentTab < zhTabs.length) {
      Logger.info('UI',
        `切换页签：${zhTabs[this.currentTab]}`,
        `Tab switched: ${enTabs[this.currentTab]}`);
    }
    this.publishActiveList();
  }

  private onSectionChanged(): void {
    const zhSecs: string[] = ['推荐', '百科', 'Linux 命令', 'OpenHarmony API', 'FastAPI 文档', 'Spring Boot 文档'];
    const enSecs: string[] = ['Recommend', 'Encyclopedia', 'Linux commands', 'OpenHarmony API', 'FastAPI docs', 'Spring Boot docs'];
    if (this.homeSection >= 0 && this.homeSection < zhSecs.length) {
      Logger.info('UI',
        `切换首页板块：${zhSecs[this.homeSection]}`,
        `Home section switched: ${enSecs[this.homeSection]}`);
    }
    this.publishActiveList();
  }

  // 导航名称 → 双语标签（navBar = Navigation 首页内容）
  private navLabel(name: string, zh: boolean): string {
    if (name === 'navBar') {
      return zh ? '首页' : 'Home';
    }
    if (name === 'Search') {
      return zh ? '搜索' : 'Search';
    }
    if (name === 'CommandDetail') {
      return zh ? '命令详情' : 'Command detail';
    }
    if (name === 'PldbDetail') {
      return zh ? '百科详情' : 'Encyclopedia detail';
    }
    if (name === 'OhosKit') {
      return zh ? 'Kit 文档列表' : 'Kit doc list';
    }
    if (name === 'OhosDoc') {
      return zh ? 'OpenHarmony 文档' : 'OpenHarmony doc';
    }
    if (name === 'FastapiDoc') {
      return zh ? 'FastAPI 文档' : 'FastAPI doc';
    }
    if (name === 'SpringDoc') {
      return zh ? 'Spring Boot 文档' : 'Spring Boot doc';
    }
    if (name === 'SpringProps') {
      return zh ? '应用属性速查' : 'App properties';
    }
    if (name === 'About') {
      return zh ? '关于' : 'About';
    }
    if (name === 'PermissionTool') {
      return zh ? '权限工具' : 'Permission tool';
    }
    if (name === 'TimestampTool') {
      return zh ? '时间戳工具' : 'Timestamp tool';
    }
    if (name === 'HashTool') {
      return zh ? '哈希工具' : 'Hash tool';
    }
    if (name === 'PathTool') {
      return zh ? '路径工具' : 'Path tool';
    }
    return name;
  }

  // 导航切换日志：from → to 双语记录（同名切换忽略）
  private logNavSwitch(from: NavDestinationContext | 'navBar', to: NavDestinationContext | 'navBar'): void {
    const fromRaw: string = typeof from === 'string' ? from : from.pathInfo.name;
    const toRaw: string = typeof to === 'string' ? to : to.pathInfo.name;
    if (fromRaw === toRaw) {
      return;
    }
    Logger.info('Nav',
      `页面切换：${this.navLabel(fromRaw, true)} → ${this.navLabel(toRaw, true)}`,
      `Navigation: ${this.navLabel(fromRaw, false)} -> ${this.navLabel(toRaw, false)}`);
  }

  // 首页板块区：顶栏（菜单按钮 + 板块菜单 + 搜索按钮）固定不随横滑移动，
  // 仅下方内容区四页常驻不重载，横滑时跟手平移并交叉淡入淡出，松手后动画吸附
  @Builder
  HomeSectionContent() {
    Column() {
      this.HomeTopBar()

      Stack() {
        Stack() {
          RecommendFeedPage()
        }
        .width('100%').height('100%')
        .translate({ x: (0 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(0))

        Stack() {
          EncyclopediaPage()
        }
        .width('100%').height('100%')
        .translate({ x: (1 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(1))

        Stack() {
          HomePage()
        }
        .width('100%').height('100%')
        .translate({ x: (2 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(2))

        Stack() {
          OhosPage()
        }
        .width('100%').height('100%')
        .translate({ x: (3 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(3))

        Stack() {
          FastapiPage()
        }
        .width('100%').height('100%')
        .translate({ x: (4 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(4))

        Stack() {
          SpringBootPage()
        }
        .width('100%').height('100%')
        .translate({ x: (5 - this.homeSection) * this.screenWidth + this.dragOffset })
        .opacity(this.pageOpacity(5))
      }
      .width('100%')
      .layoutWeight(1)
      .clip(true)
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 12 })
          .onActionStart((event: GestureEvent) => { this.onSwipeStart(event); })
          .onActionUpdate((event: GestureEvent) => { this.onSwipeUpdate(event); })
          .onActionEnd((event: GestureEvent) => { this.onSwipeEnd(event); })
          .onActionCancel(() => { this.onSwipeCancel(); })
      )
    }
    .width('100%').height('100%')
    .backgroundColor(this.colors().bg)
  }

  // 固定顶栏：板块左右切换/横滑时保持不动，只有下方内容区在动
  @Builder
  HomeTopBar() {
    Row({ space: 12 }) {
      MenuButton()

      HomeMenuRow()
        .layoutWeight(1)

      Stack() {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(20).fontColor([this.colors().text1])
      }
      .width(46).height(46).borderRadius(23)
      .backgroundColor(this.colors().surface)
      .shadow({ radius: 12, color: Ui.a('#000000', this.isDark ? 0.4 : 0.10), offsetX: 0, offsetY: 4 })
      .onClick(() => {
        Haptic.tap();
        this.pathStack.pushPathByName('Search', '');
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: this.topInset + 14, bottom: 6 })
  }

  // 板块页透明度：离视口越远越透明，滑动过程中形成淡入淡出
  private pageOpacity(section: number): number {
    if (this.screenWidth <= 0) {
      return section === this.homeSection ? 1 : 0;
    }
    const pos: number = (section - this.homeSection) * this.screenWidth + this.dragOffset;
    const dist: number = Math.abs(pos);
    if (dist >= this.screenWidth) {
      return 0;
    }
    return 1 - dist / this.screenWidth;
  }

  // 横滑开始：记录起点；起始于屏幕左右边缘（系统返回手势区）的滑动不参与切换
  private onSwipeStart(event: GestureEvent): void {
    this.swipeStartX = event.fingerList[0].displayX;
    this.swipeRawDx = 0;
    const edgeZone: number = 32;
    this.swipeFromEdge = this.swipeStartX < edgeZone
      || (this.screenWidth > 0 && this.swipeStartX > this.screenWidth - edgeZone);
    if (!this.swipeFromEdge) {
      // 横滑进行中：卡片拦截点击，避免滑动被当成点按
      AppStorage.setOrCreate('homeSwipeActive', true);
    }
  }

  // 横滑跟手：首/末板块不能真正切页时给阻尼「拉伸」反馈——
  // 首板块继续右滑：阻尼拉开，松手位移足够则唤醒侧边抽屉；
  // 末板块（OpenHarmony）继续左滑：阻尼跟手离开边缘一点，松手弹簧回弹，提示已到底
  private onSwipeUpdate(event: GestureEvent): void {
    if (this.swipeFromEdge) {
      return;
    }
    let dx: number = event.offsetX;
    this.swipeRawDx = dx;
    if (dx > 0 && this.homeSection <= 0) {
      dx = Math.min(dx * 0.25, 40);
    }
    if (dx < 0 && this.homeSection >= 5) {
      dx = -Math.min(-dx * 0.25, 40);
    }
    this.dragOffset = dx;
  }

  // 横滑结束：位移足够则动画切到相邻板块，否则平滑回弹
  private onSwipeEnd(event: GestureEvent): void {
    AppStorage.setOrCreate('homeSwipeActive', false);
    AppStorage.setOrCreate('homeSwipeEndAt', Date.now());
    if (this.swipeFromEdge) {
      return;
    }
    const dx: number = this.dragOffset;
    const rawDx: number = this.swipeRawDx;
    // 已是最左板块还继续右滑：位移足够则唤醒侧边抽屉
    const wakeThreshold: number = this.screenWidth > 0 ? this.screenWidth * 0.15 : 60;
    if (this.homeSection <= 0 && rawDx >= wakeThreshold) {
      Haptic.tap();
      // 边缘右滑唤醒抽屉固定进入设置页（上次可能停留在日志页）
      AppStorage.setOrCreate('drawerView', 'settings');
      AppStorage.setOrCreate('drawerOpen', true);
      this.getUIContext().animateTo({ duration: 220, curve: Curve.Friction }, () => {
        this.dragOffset = 0;
      });
      return;
    }
    const threshold: number = this.screenWidth > 0 ? this.screenWidth * 0.25 : 90;
    let target: number = this.homeSection;
    if (dx <= -threshold && this.homeSection < 5) {
      target = this.homeSection + 1;
    } else if (dx >= threshold && this.homeSection > 0) {
      target = this.homeSection - 1;
    }
    if (target !== this.homeSection) {
      Haptic.tap();
      this.getUIContext().animateTo({ duration: 280, curve: Curve.Friction }, () => {
        this.homeSection = target;
        this.dragOffset = 0;
      });
    } else {
      // 未能切页（位移不足或已在边缘拉伸）：弹簧曲线回弹，末板块边缘有轻微过冲回缩的「到底」手感
      this.getUIContext().animateTo({
        duration: 380,
        curve: curves.springCurve(0, 1, 228, 16)
      }, () => {
        this.dragOffset = 0;
      });
    }
  }

  // 横滑被系统手势打断（如边缘返回）：平滑回弹到当前板块
  private onSwipeCancel(): void {
    AppStorage.setOrCreate('homeSwipeActive', false);
    AppStorage.setOrCreate('homeSwipeEndAt', Date.now());
    if (this.dragOffset !== 0) {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.Friction }, () => {
        this.dragOffset = 0;
      });
    }
  }

  @Builder
  PageMap(name: string) {
    if (name === 'CommandDetail') {
      CommandDetailPage()
    } else if (name === 'Search') {
      SearchPage()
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
    } else if (name === 'OhosKit') {
      OhosKitPage()
    } else if (name === 'OhosDoc') {
      OhosDocPage()
    } else if (name === 'FastapiDoc') {
      FastapiDocPage()
    } else if (name === 'SpringDoc') {
      SpringDocPage()
    } else if (name === 'SpringProps') {
      SpringPropsPage()
    } else if (name === 'About') {
      AboutPage()
    }
  }
}
