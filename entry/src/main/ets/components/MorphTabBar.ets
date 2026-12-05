import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';

interface BarItem {
  zh: string;
  en: string;
  icon: Resource;
}

/**
 * 底部形态栏滚动判定：各主列表页共用。
 * 深滚超过 COLLAPSE_Y 且向下推动累计达 PULL_DEPTH → 收缩为返回顶部箭头；
 * 向上回拉累计达 PULL_DEPTH（约 5~10vp）或回到 EXPAND_Y 以内 → 立即展开回页签。
 * 单向累计深度保证形态切换「果断、一次到位」，不因微滚动反复抖动。
 */
export class MorphBarLogic {
  static readonly COLLAPSE_Y: number = 420;
  static readonly EXPAND_Y: number = 180;
  // 果断触发深度（vp）：向上回拉/向下推动单向累计到该深度才变形
  static readonly PULL_DEPTH: number = 8;

  static shouldCollapse(mode: boolean, y: number, down: number): boolean {
    return !mode && y > MorphBarLogic.COLLAPSE_Y && down >= MorphBarLogic.PULL_DEPTH;
  }

  static shouldExpand(mode: boolean, y: number, up: number, bouncing: boolean): boolean {
    if (mode && y < MorphBarLogic.EXPAND_Y) {
      return true;
    }
    if (bouncing) {
      // 列表触底弹簧回弹的向上位移不是真实回拉，忽略，防止形态反复
      return false;
    }
    return mode && up >= MorphBarLogic.PULL_DEPTH;
  }
}

// 单个页签：独立子组件持有自己的状态观察，选中态高亮随 currentTab 即时刷新，
// 避免 ForEach 键值携带 currentTab 导致切页签时整体重建闪烁
@Component
struct MorphTabItem {
  @StorageLink('currentTab') currentTab: number = 0;
  @StorageLink('lang') lang: Lang = Lang.ZH;
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('backTopMode') backTopMode: boolean = false;
  idx: number = 0;
  item: BarItem = { zh: '', en: '', icon: $r('sys.symbol.house') };

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private switchTab(): void {
    // 收起态页签已隐藏，不响应点按
    if (this.backTopMode || this.idx === this.currentTab) {
      return;
    }
    Haptic.tap();
    this.getUIContext().animateTo({ duration: 160, curve: Curve.Friction }, () => {
      this.currentTab = this.idx;
    });
  }

  build() {
    Column({ space: 4 }) {
      SymbolGlyph(this.item.icon)
        .fontSize(21)
        .fontColor([this.currentTab === this.idx ? this.colors().accent : this.colors().text3])
      Text(this.lang === Lang.ZH ? this.item.zh : this.item.en)
        .fontSize(10)
        .maxLines(1)
        .fontColor(this.currentTab === this.idx ? this.colors().accent : this.colors().text3)
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => { this.switchTab(); })
  }
}

/**
 * 底部形态可变浮动栏（替代系统 Tabs 页签栏 + 各页返回顶部悬浮按钮）：
 * - 展开态：三页签胶囊（首页/工具/收藏），磨砂玻璃材质浮于底部安全区上方
 * - 收起态（backTopMode）：当前激活页深滚超过阈值，胶囊收缩为圆形「返回顶部」箭头；
 *   用户回拉立即展开回三页签
 * 形态由激活滚动页驱动（Index 下发 activeListId）；点箭头广播 backTopTick，激活页平滑滚回顶部。
 * 外层容器 hitTestBehavior(None)：空白区域穿透不挡列表滚动，仅胶囊本身可点。
 * 材质说明：官方沉浸光感 systemMaterial 仅在 Navigation 标题栏 / 横向 Tabs 底部 TabBar / 弹窗类
 * 组件内生效，自定义浮动胶囊在生效范围外（设置了也不渲染，只剩透明底）。
 * 按官方 FAQ 建议改用通用属性模拟：COMPONENT_THICK 背景模糊 + 半透表面色 + 高光描边 + 阴影。
 */
@Component
export struct MorphTabBar {
  @StorageProp('backTopMode') @Watch('onModeChanged') backTopMode: boolean = false;
  // 渲染镜像：内容交叉淡化（mode，快速完成）与胶囊宽度弹簧形变（pillCollapsed）分离驱动，
  // 避免页签在宽度形变过程中被压扁拖影
  @State mode: boolean = false;
  @State pillCollapsed: boolean = false;
  @StorageProp('isDark') isDark: boolean = false;
  @StorageLink('lightSense') lightSense: boolean = true;
  @StorageProp('bottomInset') bottomInset: number = 0;

  private items: BarItem[] = [
    { zh: '首页', en: 'Home', icon: $r('sys.symbol.house') },
    { zh: '工具', en: 'Tools', icon: $r('sys.symbol.wrench_and_screwdriver') },
    { zh: '收藏', en: 'Favorites', icon: $r('sys.symbol.star') }
  ];

  aboutToAppear(): void {
    this.mode = this.backTopMode;
    this.pillCollapsed = this.backTopMode;
  }

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  // 形态切换：宽度与内容交叉淡化共用一段短促干脆的缓出动画（无过冲、不拖沓），
  // 回拉到位立即完整呈现，避免「想出现又不想出现」的抖动观感
  private onModeChanged(): void {
    this.getUIContext().animateTo({ duration: 240, curve: Curve.Friction }, () => {
      this.mode = this.backTopMode;
      this.pillCollapsed = this.backTopMode;
    });
  }

  // 返回顶部：广播 backTopTick，当前激活页收到后平滑滚回顶部
  private backToTop(): void {
    if (!this.backTopMode) {
      return;
    }
    Haptic.tap();
    AppStorage.setOrCreate('backTopTick', Date.now());
  }

  @Builder
  PillContent() {
    // 三页签（展开态）：独立子组件，键值稳定不随切换重建
    Row() {
      ForEach(this.items, (item: BarItem, idx: number) => {
        MorphTabItem({ idx: idx, item: item })
      }, (item: BarItem, idx: number) => `${idx}`)
    }
    .width('100%').height('100%')
    .opacity(this.mode ? 0 : 1)
    .scale({ x: this.mode ? 0.35 : 1, y: this.mode ? 0.35 : 1 })
    // 展开态页签可点；收起态让出命中区域
    .hitTestBehavior(this.mode ? HitTestMode.None : HitTestMode.Default)

    // 返回顶部箭头（收起态浮现）
    Stack() {
      SymbolGlyph($r('sys.symbol.chevron_up'))
        .fontSize(22)
        .fontColor([this.colors().accent])
    }
    .width('100%').height('100%')
    .opacity(this.mode ? 1 : 0)
    .scale({ x: this.mode ? 1 : 0.35, y: this.mode ? 1 : 0.35 })
    // 收起态箭头可点；展开态让出命中区域，避免透明箭头层盖住页签吞掉点击
    .hitTestBehavior(this.mode ? HitTestMode.Default : HitTestMode.None)
    .onClick(() => { this.backToTop(); })
  }

  // 磨砂玻璃底色：模糊之上叠一层半透表面色，保证文字可读、背后内容只透出朦胧轮廓
  private glassTint(): string {
    return Ui.a(this.colors().surface, this.isDark ? 0.72 : 0.78);
  }

  // 玻璃边缘高光描边：浅色白色亮边、深色微白内衬，勾勒出胶囊轮廓的「材质感」
  private glassStroke(): string {
    return this.isDark ? Ui.a('#FFFFFF', 0.08) : Ui.a('#FFFFFF', 0.65);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack() {
        this.PillContent()
      }
      .width(this.pillCollapsed ? 56 : 252)
      .height(56)
      .borderRadius(28)
      // 「沉浸观感」模拟：厚重背景模糊 + 半透表面色 + 描边高光 + 投影。
      // systemMaterial 官方材质对本组件不生效（不在标题栏/底部 TabBar 生效范围内），
      // 曾因此只剩透明底——透出列表文字与页签叠在一起，观感极差。
      .backgroundBlurStyle(this.lightSense ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
      .backgroundColor(this.lightSense ? this.glassTint() : this.colors().surface)
      .border({ width: 1, color: this.glassStroke() })
      .shadow({
        radius: 18,
        color: Ui.a('#000000', this.isDark ? 0.45 : 0.10),
        offsetX: 0,
        offsetY: 6
      })
      // 避让系统导航条：至少 28vp、且始终高于手势条区域，不与其冲突
      .margin({ bottom: Math.max(28, 12 + this.bottomInset) })
    }
    .width('100%').height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}
