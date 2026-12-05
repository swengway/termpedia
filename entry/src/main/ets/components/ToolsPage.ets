import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { MenuButton } from './AppDrawer';
import { MorphBarLogic } from './MorphTabBar';

interface ToolItem {
  key: string;
  zh: string;
  en: string;
  descZh: string;
  descEn: string;
  icon: Resource;
  route: string;
}

@Component
export struct ToolsPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @State private pressedKey: string = '';
  // 列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'tools';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判，避免底部栏形态反复抽动
  private bottomBounce: boolean = false;
  // 单向累计回拉/推动深度（vp）：方向反转清零对方；累计达果断深度才切换形态
  private pullUp: number = 0;
  private pullDown: number = 0;
  private scroller: Scroller = new Scroller();

  private tools: ToolItem[] = [
    {
      key: 'perm', zh: '权限转换器', en: 'Permission converter',
      descZh: '数字与符号权限互转，生成 chmod 命令',
      descEn: 'Convert octal and symbolic permissions, generate chmod',
      icon: $r('sys.symbol.lock'), route: 'PermissionTool'
    },
    {
      key: 'ts', zh: '时间戳转换器', en: 'Timestamp converter',
      descZh: 'Unix 时间戳与日期时间互转',
      descEn: 'Convert between Unix timestamp and date-time',
      icon: $r('sys.symbol.clock'), route: 'TimestampTool'
    },
    {
      key: 'hash', zh: '哈希校验工具', en: 'Hash checker',
      descZh: '校验文本或文件的 MD5 / SHA 哈希值',
      descEn: 'Verify MD5 / SHA hashes of text or files',
      icon: $r('sys.symbol.magnifyingglass'), route: 'HashTool'
    },
    {
      key: 'paths', zh: '目录结构查询', en: 'Directory lookup',
      descZh: 'FHS 目录、/etc 配置、日志与虚拟文件系统速查',
      descEn: 'Quick reference for FHS directories, configs and logs',
      icon: $r('sys.symbol.folder'), route: 'PathTool'
    }
  ];

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private openTool(tool: ToolItem): void {
    Haptic.tap();
    this.pathStack.pushPathByName(tool.route, '');
  }

  private scrollToTop(): void {
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  private isActiveList(): boolean {
    return this.activeListId === this.listId;
  }

  // 列表滚动：深滚收缩底部栏为箭头；向上回拉或接近顶部立即展开回页签
  private onListScroll(): void {
    const y: number = this.scroller.currentOffset().yOffset;
    const dy: number = y - this.lastScrollY;
    this.lastScrollY = y;
    if (!this.isActiveList()) {
      return;
    }
    if (dy < 0) {
      this.pullUp += -dy;
      this.pullDown = 0;
    } else if (dy > 0) {
      this.pullDown += dy;
      this.pullUp = 0;
    }
    if (MorphBarLogic.shouldCollapse(this.backTopMode, y, this.pullDown)) {
      this.pullUp = 0;
      this.pullDown = 0;
      AppStorage.setOrCreate('backTopMode', true);
    } else if (MorphBarLogic.shouldExpand(this.backTopMode, y, this.pullUp, this.bottomBounce)) {
      this.pullUp = 0;
      this.pullDown = 0;
      AppStorage.setOrCreate('backTopMode', false);
    }
  }

  // 成为激活页（切 tab）：按当前滚动深度重算底部栏形态
  private onActiveListChanged(): void {
    if (!this.isActiveList()) {
      return;
    }
    this.lastScrollY = this.scroller.currentOffset().yOffset;
    this.pullUp = 0;
    this.pullDown = 0;
    AppStorage.setOrCreate('backTopMode', this.lastScrollY > MorphBarLogic.COLLAPSE_Y);
  }

  // 底部栏箭头：平滑滚回顶部
  private onBackTopTick(): void {
    if (this.isActiveList()) {
      this.scrollToTop();
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        MenuButton()

        Column({ space: 4 }) {
          Text(this.t('工具', 'Tools'))
            .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
          Text(this.t('实用小工具，离线可用', 'Handy offline utilities'))
            .fontSize(14).fontColor(this.colors().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 16 })

      Scroll(this.scroller) {
        Column({ space: 14 }) {
          ForEach(this.tools, (tool: ToolItem) => {
            this.ToolCard(tool)
          }, (tool: ToolItem) => tool.key)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: this.tabListTail })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
      .onScroll(() => { this.onListScroll(); })
      .onScrollEdge((edge: Edge) => {
        if (edge === Edge.Bottom) {
          this.bottomBounce = true;
        }
      })
      .onScrollStop(() => { this.bottomBounce = false; this.pullUp = 0; this.pullDown = 0; })
    }
    .width('100%').height('100%')
    .padding({ top: this.topInset })
    .backgroundColor(this.colors().bg)
  }

  @Builder
  ToolCard(tool: ToolItem) {
    Row({ space: 14 }) {
      Stack() {
        SymbolGlyph(tool.icon)
          .fontSize(24).fontColor([this.colors().accent])
      }
      .width(50).height(50).borderRadius(15)
      .backgroundColor(this.colors().accentSoft)

      Column({ space: 4 }) {
        Text(this.lang === Lang.ZH ? tool.zh : tool.en)
          .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        Text(this.lang === Lang.ZH ? tool.descZh : tool.descEn)
          .fontSize(13).fontColor(this.colors().text3)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16).fontColor([this.colors().text3])
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.pressedKey === tool.key && this.pressGlow
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.14)
      : this.colors().surface)
    .borderRadius(20)
    .border({
      width: 1.5,
      color: this.pressedKey === tool.key && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : this.colors().border
    })
    .shadow({
      radius: this.pressedKey === tool.key && this.pressGlow ? 26 : 14,
      color: this.pressedKey === tool.key && this.pressGlow
        ? Ui.a(this.colors().accent, 0.4)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0, offsetY: 6
    })
    .scale({ x: this.pressedKey === tool.key ? 0.98 : 1, y: this.pressedKey === tool.key ? 0.98 : 1 })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedKey = tool.key; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedKey = ''; });
      }
    })
    .onClick(() => { this.openTool(tool); })
  }
}
