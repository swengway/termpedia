import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { OhosKit } from '../model/Ohos';
import { OhosRepository } from '../data/OhosRepository';
import { MorphBarLogic } from './MorphTabBar';

interface SubsystemChip {
  key: string;      // 归一化键（小写），'' = 全部
  display: string;  // 展示名（首个见到的原始大小写）
  kitCount: number;
  docCount: number;
}

/**
 * 首页第 3 板块：OpenHarmony Kit API 文档库。
 *
 * 一 Kit 一卡（49 张，按主导子系统去重——按 subsystem 分组曾把同一 Kit
 * 重复展示多达 21 次）；顶部子系统过滤 chips（大小写归一，48 → ~29 个）；
 * 双列紧凑网格；点按进入该 Kit 的文档列表（NavDestination 'OhosKit'）。
 */
@Component
export struct OhosPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  // 首页板块横滑进行中/刚结束：拦截点击，避免滑动被识别为点按
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;
  // 列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;

  @State kits: OhosKit[] = [];
  @State chips: SubsystemChip[] = [];
  @State selectedChip: string = '';
  @State totalDocs: number = 0;
  @State loading: boolean = true;
  @State pressedKit: string = '';
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'ohos';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判，避免底部栏形态反复抽动
  private bottomBounce: boolean = false;
  // 单向累计回拉/推动深度（vp）：方向反转清零对方；累计达果断深度才切换形态
  private pullUp: number = 0;
  private pullDown: number = 0;
  private scroller: Scroller = new Scroller();

  private swipeBlocked(): boolean {
    return this.swipeActive || (Date.now() - this.swipeEndAt) < 400;
  }

  private colors() {
    return Ui.colors(this.isDark);
  }

  private t(zh: string, en: string): string {
    return Ui.t(this.lang, zh, en);
  }

  private scrollToTop(): void {
    if (this.scroller.currentOffset() === undefined) {
      return;
    }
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

  // 成为激活页（切 tab / 横滑切板块）：按当前滚动深度重算底部栏形态
  private onActiveListChanged(): void {
    if (!this.isActiveList()) {
      return;
    }
    this.lastScrollY = this.safeScrollY();
    this.pullUp = 0;
    this.pullDown = 0;
    AppStorage.setOrCreate('backTopMode', this.lastScrollY > MorphBarLogic.COLLAPSE_Y);
  }

  // Scroller 未绑定组件（loading/空数据分支无 Scroll）时 currentOffset() 返回 undefined，兜底为 0
  private safeScrollY(): number {
    if (this.scroller.currentOffset() === undefined) {
      return 0;
    }
    return this.scroller.currentOffset().yOffset;
  }

  // 底部栏箭头：平滑滚回顶部
  private onBackTopTick(): void {
    if (this.isActiveList()) {
      this.scrollToTop();
    }
  }

  aboutToAppear(): void {
    this.loadKits();
  }

  onLangChanged(): void {
    this.loadKits();
  }

  // 当前过滤下的 Kit 卡列表
  private visibleKits(): OhosKit[] {
    if (this.selectedChip === '') {
      return this.kits;
    }
    const out: OhosKit[] = [];
    for (const k of this.kits) {
      if (this.normalizeSubsystem(k.subsystem) === this.selectedChip) {
        out.push(k);
      }
    }
    return out;
  }

  // 子系统归一化：大小写合并（Resourceschedule/ResourceSchedule），
  // 空值/占位归入「其他」
  private normalizeSubsystem(sub: string): string {
    const s: string = sub.trim();
    if (s === '' || s === '-') {
      return 'other';
    }
    return s.toLowerCase();
  }

  private async loadKits(): Promise<void> {
    this.loading = true;
    try {
      const kits: OhosKit[] = await OhosRepository.instance.listKits(this.lang);
      // 防御性去重：同 kit 多行时保留文档数最多的一行
      const byKit: Map<string, OhosKit> = new Map<string, OhosKit>();
      let total: number = 0;
      for (const kit of kits) {
        total += kit.docCount;
        const exist: OhosKit | undefined = byKit.get(kit.kit);
        if (exist === undefined || kit.docCount > exist.docCount) {
          byKit.set(kit.kit, kit);
        }
      }
      const deduped: OhosKit[] = [];
      byKit.forEach((kit: OhosKit) => {
        deduped.push(kit);
      });
      deduped.sort((a: OhosKit, b: OhosKit): number => {
        if (a.docCount !== b.docCount) {
          return b.docCount - a.docCount;
        }
        return a.kit < b.kit ? -1 : 1;
      });
      this.kits = deduped;
      this.totalDocs = total;
      this.chips = this.buildChips(deduped);
      // 语言切换后当前选中的子系统可能已不存在，兜底回「全部」
      if (this.selectedChip !== '' && !this.chipsHas(this.selectedChip)) {
        this.selectedChip = '';
      }
    } catch (err) {
      this.kits = [];
      this.chips = [];
      this.totalDocs = 0;
    }
    this.loading = false;
  }

  private chipsHas(key: string): boolean {
    for (const c of this.chips) {
      if (c.key === key) {
        return true;
      }
    }
    return false;
  }

  // 子系统过滤 chips：按主导子系统聚合（一 Kit 只计入一次），
  // 大小写归一合并，按文档规模排序
  private buildChips(kits: OhosKit[]): SubsystemChip[] {
    const byKey: Map<string, SubsystemChip> = new Map<string, SubsystemChip>();
    for (const k of kits) {
      const key: string = this.normalizeSubsystem(k.subsystem);
      const exist: SubsystemChip | undefined = byKey.get(key);
      if (exist === undefined) {
        const display: string = key === 'other' ? this.t('其他', 'Other')
          : k.subsystem.trim();
        byKey.set(key, {
          key: key,
          display: display,
          kitCount: 1,
          docCount: k.docCount
        });
      } else {
        exist.kitCount += 1;
        exist.docCount += k.docCount;
      }
    }
    const chips: SubsystemChip[] = [];
    byKey.forEach((chip: SubsystemChip) => {
      chips.push(chip);
    });
    chips.sort((a: SubsystemChip, b: SubsystemChip): number => {
      if (a.docCount !== b.docCount) {
        return b.docCount - a.docCount;
      }
      return a.display < b.display ? -1 : 1;
    });
    return chips;
  }

  build() {
    Column() {
      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(38).height(38).color(this.colors().accent)
          Text(this.t('正在加载 OpenHarmony API 库…', 'Loading OpenHarmony API docs…'))
            .fontSize(13).fontColor(this.colors().text3)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.kits.length === 0) {
        Column({ space: 10 }) {
          Text('?')
            .fontSize(34).fontColor(this.colors().text3)
          Text(this.t('OpenHarmony 数据不可用', 'OpenHarmony data unavailable'))
            .fontSize(14).fontColor(this.colors().text3)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        this.HeaderStats()
        this.ChipStrip()
        Scroll(this.scroller) {
          Column() {
            GridRow({
              columns: 2,
              gutter: { x: Ui.gapM, y: Ui.gapM }
            }) {
              ForEach(this.visibleKits(), (kit: OhosKit) => {
                GridCol({ span: 1 }) {
                  this.KitCard(kit)
                }
              }, (kit: OhosKit) => `${kit.kit}_${kit.docCount}_${this.lang}_${this.selectedChip}`)
            }
            .width('100%')
            Row().width('100%').height(this.tabListTail)
          }
          .width('100%')
          .padding({ left: Ui.padPage, right: Ui.padPage })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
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
    }
    .width('100%').height('100%')
  }

  @Builder
  HeaderStats() {
    Row({ space: 8 }) {
      Text(this.t('OpenHarmony API', 'OpenHarmony API'))
        .fontSize(22).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
      Blank()
      Text(`${this.kits.length} Kit · ${this.totalDocs} ${this.t('篇文档', 'docs')}`)
        .fontSize(12.5).fontColor(this.colors().text3)
        .fontFamily('monospace')
    }
    .width('100%')
    .padding({ left: Ui.padPage, right: Ui.padPage, top: 6, bottom: 4 })
  }

  // 子系统过滤条：横向滑动，「全部」+ 各子系统（含 Kit 数），吸顶于列表之上
  @Builder
  ChipStrip() {
    Scroll() {
      Row({ space: 8 }) {
        Text(this.t('全部', 'All'))
          .fontSize(12.5).fontWeight(FontWeight.Medium)
          .fontColor(this.selectedChip === '' ? '#FFFFFF' : this.colors().text2)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .backgroundColor(this.selectedChip === '' ? this.colors().accent : this.colors().surface)
          .borderRadius(999)
          .border({ width: 1, color: this.selectedChip === '' ? this.colors().accent : this.colors().border })
          .onClick(() => {
            if (this.selectedChip !== '') {
              Haptic.tap();
              this.selectedChip = '';
            }
          })
        ForEach(this.chips, (chip: SubsystemChip) => {
          Text(`${chip.display} ${chip.kitCount}`)
            .fontSize(12.5)
            .fontColor(this.selectedChip === chip.key ? '#FFFFFF' : this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.selectedChip === chip.key ? this.colors().accent : this.colors().surface)
            .borderRadius(999)
            .border({
              width: 1,
              color: this.selectedChip === chip.key ? this.colors().accent : this.colors().border
            })
            .onClick(() => {
              Haptic.tap();
              this.selectedChip = chip.key;
            })
        }, (chip: SubsystemChip) => `${chip.key}_${chip.kitCount}_${this.selectedChip}_${this.lang}`)
      }
      .padding({ left: Ui.padPage, right: Ui.padPage })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Start)
    .width('100%')
    .margin({ bottom: Ui.gapM })
  }

  @Builder
  KitCard(kit: OhosKit) {
    Column({ space: 8 }) {
      Text(kit.kitDisplay !== '' ? kit.kitDisplay : kit.kitName)
        .fontSize(13.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .minLines(2)
        .lineHeight(18)
        .width('100%')

      Row({ space: 6 }) {
        Text(`${kit.docCount}`)
          .fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent).fontFamily('monospace')
        Text(this.t('篇', 'docs'))
          .fontSize(10.5).fontColor(this.colors().text3)
        Blank()
        Text(kit.subsystem.trim() === '' || kit.subsystem.trim() === '-'
          ? this.t('其他', 'Other') : kit.subsystem.trim())
          .fontSize(10).fontColor(this.colors().text3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '50%' })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 13, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.pressedKit === kit.kit && this.pressGlow
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressedKit === kit.kit && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressedKit === kit.kit && this.pressGlow ? 30 : 16,
      color: this.pressedKit === kit.kit && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressedKit === kit.kit && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressedKit === kit.kit ? 0.975 : 1, y: this.pressedKit === kit.kit ? 0.975 : 1 })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedKit = kit.kit; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedKit = ''; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('OhosKit', kit.kit);
    })
  }
}
