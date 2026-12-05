import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { SpringSection, SpringPageSummary } from '../model/Spring';
import { SpringRepository } from '../data/SpringRepository';
import { MorphBarLogic } from './MorphTabBar';

// 目录树分组：depth 0 父页开组，紧随其后的 depth ≥ 1 子页挂到该组
// （构建期保证子页在目录顺序上紧随父页；Spring 文档最深 4 层，depth ≥ 1 一律视为子页）
interface SpTreeGroup {
  parent: SpringPageSummary;
  children: SpringPageSummary[];
}

/**
 * 首页第 5 板块：Spring Boot 官方文档库（296/298 页，9 个分区，双语独立）。
 *
 * 单页目录浏览器（与 FastapiPage 同构，全库检索统一走全局搜索页）：
 * - 分区 chips 按 section_key 切换（双语归一，zh 模式并入仅英文页计数）；
 * - 目录树：父页展开/收起子页，仅英文页带 EN 角标；
 * - 应用属性速查入口卡：跳转 'SpringProps'（spring_property 19 分类 ~2000 项）。
 */
@Component
export struct SpringBootPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  // 首页板块横滑进行中/刚结束：拦截点击，避免滑动被识别为点按
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;
  // 列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;
  // 详情页分区标签回跳：预选分区（按 section_key）
  @StorageProp('spPickSection') spPickSection: string = '';
  @StorageProp('spPickTick') @Watch('onPickSection') spPickTick: number = 0;

  @State sections: SpringSection[] = [];
  @State totalPages: number = 0;
  @State versionNote: string = '';
  @State allPages: SpringPageSummary[] = [];
  @State selectedKey: string = '';
  @State expandedIds: string[] = [];
  @State loading: boolean = true;
  @State pressedId: string = '';
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'spring';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判
  private bottomBounce: boolean = false;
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

  private onActiveListChanged(): void {
    if (!this.isActiveList()) {
      return;
    }
    this.lastScrollY = this.safeScrollY();
    this.pullUp = 0;
    this.pullDown = 0;
    AppStorage.setOrCreate('backTopMode', this.lastScrollY > MorphBarLogic.COLLAPSE_Y);
  }

  private safeScrollY(): number {
    if (this.scroller.currentOffset() === undefined) {
      return 0;
    }
    return this.scroller.currentOffset().yOffset;
  }

  private onBackTopTick(): void {
    if (this.isActiveList()) {
      this.scrollToTop();
    }
  }

  aboutToAppear(): void {
    this.loadAll();
  }

  onLangChanged(): void {
    this.loadAll();
  }

  // 详情页分区标签回跳：预选分区并滚回顶部
  private onPickSection(): void {
    if (this.spPickSection !== '' && this.hasKey(this.spPickSection)) {
      this.selectedKey = this.spPickSection;
      this.scrollToTop();
    }
  }

  private hasKey(key: string): boolean {
    for (const sec of this.sections) {
      if (sec.key === key) {
        return true;
      }
    }
    return false;
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    try {
      const sections: SpringSection[] = await SpringRepository.instance.listSections(this.lang);
      const pages: SpringPageSummary[] = await SpringRepository.instance.listAllPages(this.lang);
      const version: string = await SpringRepository.instance.versionNote(this.lang);
      let total: number = 0;
      for (const sec of sections) {
        total += sec.pageCount;
      }
      this.sections = sections;
      this.allPages = pages;
      this.totalPages = total;
      this.versionNote = version;
      // 语言切换后选中分区可能不存在：回退第一个分区
      if (!this.hasKey(this.selectedKey) && sections.length > 0) {
        this.selectedKey = sections[0].key;
      }
      // 详情页回跳预选
      if (this.spPickSection !== '' && this.hasKey(this.spPickSection)) {
        this.selectedKey = this.spPickSection;
      }
    } catch (err) {
      this.sections = [];
      this.allPages = [];
      this.totalPages = 0;
      this.versionNote = '';
      this.selectedKey = '';
    }
    this.loading = false;
  }

  // 当前分区全部文档页（含子页与仅英文页，保持目录顺序）
  private sectionPages(): SpringPageSummary[] {
    const out: SpringPageSummary[] = [];
    for (const p of this.allPages) {
      if (p.sectionKey === this.selectedKey) {
        out.push(p);
      }
    }
    return out;
  }

  // 目录树分组：depth 0 父页开组，depth ≥ 1 子页挂到最近父页
  private buildGroups(pages: SpringPageSummary[]): SpTreeGroup[] {
    const groups: SpTreeGroup[] = [];
    let current: SpTreeGroup | null = null;
    for (const p of pages) {
      if (p.depth <= 0 || current === null) {
        current = { parent: p, children: [] };
        groups.push(current);
      } else {
        current.children.push(p);
      }
    }
    return groups;
  }

  private isExpanded(id: string): boolean {
    return this.expandedIds.indexOf(id) >= 0;
  }

  // 展开/收起子页（key 含展开态，仅重建被切换的分组）
  private toggleGroup(id: string): void {
    animateTo({ duration: 220, curve: Curve.Friction }, () => {
      const idx: number = this.expandedIds.indexOf(id);
      if (idx >= 0) {
        this.expandedIds.splice(idx, 1);
      } else {
        this.expandedIds.push(id);
      }
    });
  }

  // 行按压反馈开关
  private rowPressed(id: string): boolean {
    return this.pressedId === id && this.pressGlow;
  }

  build() {
    Column() {
      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(38).height(38).color(this.colors().accent)
          Text(this.t('正在加载 Spring Boot 文档…', 'Loading Spring Boot docs…'))
            .fontSize(13).fontColor(this.colors().text3)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.sections.length === 0) {
        Column({ space: 10 }) {
          Text('?')
            .fontSize(34).fontColor(this.colors().text3)
          Text(this.t('Spring Boot 数据不可用', 'Spring Boot data unavailable'))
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
            this.PropsEntryCard()
            this.TreeList()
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
      Text('Spring Boot')
        .fontSize(21).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(1)
      if (this.versionNote !== '') {
        Text(this.versionNote)
          .fontSize(11).fontColor(this.colors().text3)
          .fontFamily('monospace')
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(6)
      }
      Blank()
      Text(`${this.sections.length} ${this.t('分区', 'sections')} · ${this.totalPages} ${this.t('页', 'pages')}`)
        .fontSize(12.5).fontColor(this.colors().text3)
        .fontFamily('monospace')
    }
    .width('100%')
    .padding({ left: Ui.padPage, right: Ui.padPage, top: 6, bottom: 4 })
  }

  // 分区切换条：横向滑动，各分区带页数（section_key 归一，zh 模式计数含仅英文页）
  @Builder
  ChipStrip() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.sections, (sec: SpringSection) => {
          Text(`${sec.label} ${sec.pageCount}`)
            .fontSize(12.5)
            .fontColor(this.selectedKey === sec.key ? '#FFFFFF' : this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.selectedKey === sec.key
              ? this.colors().accent : this.colors().surface)
            .borderRadius(999)
            .border({
              width: 1,
              color: this.selectedKey === sec.key
                ? this.colors().accent : this.colors().border
            })
            .onClick(() => {
              if (this.selectedKey !== sec.key) {
                Haptic.tap();
                this.selectedKey = sec.key;
                this.scrollToTop();
              }
            })
        }, (sec: SpringSection) =>
          `${sec.key}_${sec.label}_${sec.pageCount}_${this.selectedKey === sec.key}_${this.lang}`)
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

  // 应用属性速查入口卡：跳转 'SpringProps'（19 分类约 2000 项 LIKE 检索）
  @Builder
  PropsEntryCard() {
    Row({ space: 12 }) {
      Stack() {
        Text('{}')
          .fontSize(16).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent)
          .fontFamily('monospace')
      }
      .width(38).height(38).borderRadius(Ui.rBlock)
      .backgroundColor(this.colors().accentSoft)

      Column({ space: 3 }) {
        Text(this.t('应用属性速查', 'Application Properties'))
          .fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
        Text(this.t('server.port、spring.datasource.url 等 ~2000 项配置', '~2000 config entries incl. server.port'))
          .fontSize(11.5).fontColor(this.colors().text3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('›')
        .fontSize(18).fontColor(this.colors().text3)
    }
    .width('100%')
    .padding({ left: 15, right: 15, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.rowPressed('__props__')
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.rowPressed('__props__') ? Ui.a(this.colors().accent, 0.85) : Color.Transparent
    })
    .shadow({
      radius: this.rowPressed('__props__') ? 30 : 16,
      color: this.rowPressed('__props__')
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.rowPressed('__props__') ? 2 : 6
    })
    .scale({
      x: this.pressedId === '__props__' ? 0.975 : 1,
      y: this.pressedId === '__props__' ? 0.975 : 1
    })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedId = '__props__'; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedId = ''; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('SpringProps', '');
    })
  }

  // 仅英文页角标（amber EN）
  @Builder
  EnOnlyBadge() {
    Text('EN')
      .fontSize(9.5).fontWeight(FontWeight.Bold)
      .fontColor(this.colors().amber)
      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
      .backgroundColor(this.colors().amberBg)
      .borderRadius(5)
  }

  // 目录树：父页卡片 + 展开后的缩进子页行
  @Builder
  TreeList() {
    if (this.sectionPages().length === 0) {
      Text(this.t('该分区暂无文档', 'No pages in this section'))
        .fontSize(13.5).fontColor(this.colors().text3)
        .padding({ top: 40 })
    }
    ForEach(this.buildGroups(this.sectionPages()), (g: SpTreeGroup) => {
      Column() {
        this.GroupCard(g)
        if (this.isExpanded(g.parent.id)) {
          ForEach(g.children, (c: SpringPageSummary) => {
            this.ChildRow(c)
          }, (c: SpringPageSummary) => `${c.id}_${this.lang}`)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }, (g: SpTreeGroup) =>
      `${g.parent.id}_${g.children.length}_${this.isExpanded(g.parent.id)}_${this.lang}_${this.selectedKey}`)
  }

  // 父页卡片：点标题列进详情；右侧箭头区（子页数 + ▸/▾）展开/收起
  @Builder
  GroupCard(g: SpTreeGroup) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(g.parent.title)
            .fontSize(14).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().text1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (g.parent.enOnly) {
            this.EnOnlyBadge()
          }
        }
        .width('100%')

        if (g.parent.description !== '') {
          Text(g.parent.description)
            .fontSize(12).fontColor(this.colors().text3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .onClick(() => {
        if (this.swipeBlocked()) {
          return;
        }
        Haptic.tap();
        this.pathStack.pushPathByName('SpringDoc', g.parent.id);
      })

      if (g.children.length > 0) {
        Row({ space: 6 }) {
          Text(`${g.children.length}`)
            .fontSize(12).fontColor(this.colors().text3)
            .fontFamily('monospace')
          Text(this.isExpanded(g.parent.id) ? '▾' : '▸')
            .fontSize(14).fontColor(this.colors().text3)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, top: 6, bottom: 6 })
        .onClick(() => {
          if (this.swipeBlocked()) {
            return;
          }
          Haptic.tap();
          this.toggleGroup(g.parent.id);
        })
      } else {
        Text('›')
          .fontSize(18).fontColor(this.colors().text3)
          .padding({ left: 6, right: 2, top: 6, bottom: 6 })
          .onClick(() => {
            if (this.swipeBlocked()) {
              return;
            }
            Haptic.tap();
            this.pathStack.pushPathByName('SpringDoc', g.parent.id);
          })
      }
    }
    .width('100%')
    .padding({ left: 15, right: 15, top: 13, bottom: 13 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.rowPressed(g.parent.id)
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.rowPressed(g.parent.id) ? Ui.a(this.colors().accent, 0.85) : Color.Transparent
    })
    .shadow({
      radius: this.rowPressed(g.parent.id) ? 30 : 16,
      color: this.rowPressed(g.parent.id)
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.rowPressed(g.parent.id) ? 2 : 6
    })
    .scale({
      x: this.pressedId === g.parent.id ? 0.975 : 1,
      y: this.pressedId === g.parent.id ? 0.975 : 1
    })
    .margin({ bottom: this.isExpanded(g.parent.id) ? Ui.gapS : Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedId = g.parent.id; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedId = ''; });
      }
    })
  }

  // 子页行：缩进 + 左侧 accent 引导线，点按进详情
  @Builder
  ChildRow(c: SpringPageSummary) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(c.title)
            .fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().text1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (c.enOnly) {
            this.EnOnlyBadge()
          }
        }
        .width('100%')

        if (c.description !== '') {
          Text(c.description)
            .fontSize(11.5).fontColor(this.colors().text3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('›')
        .fontSize(16).fontColor(this.colors().text3)
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.rowPressed(c.id)
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().surface2)
    .borderRadius(Ui.rBlock)
    .border({
      width: { left: 2.5 },
      color: this.colors().accent
    })
    .scale({
      x: this.pressedId === c.id ? 0.975 : 1,
      y: this.pressedId === c.id ? 0.975 : 1
    })
    .margin({ left: 18, bottom: Ui.gapS })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('SpringDoc', c.id);
    })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedId = c.id; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedId = ''; });
      }
    })
  }
}
