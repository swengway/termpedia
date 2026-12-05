import { Command } from '../model/Command';
import { CommandRepository } from '../data/CommandRepository';
import { CommandCard } from './CommandCard';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { CategoryInfo, CATEGORY_L1_META, CATEGORY_OTHER_KEY } from '../common/Categories';
import { CommandDataSource } from '../common/CommandDataSource';
import { COMMON_COMMANDS } from '../common/Recommend';
import { MorphBarLogic } from './MorphTabBar';

interface ScoredCmd {
  cmd: Command;
  score: number;
}

@Component
export struct HomePage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State allCommands: Command[] = [];
  @State displayedList: Command[] = [];
  @State totalCount: number = 0;
  @State loading: boolean = true;
  @State mode: number = 0;              // 0 = 探索, 1 = 最新
  @State selectedCategory: string = ''; // '' = 全部
  @State categories: CategoryInfo[] = [];
  @State refreshing: boolean = false;
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'home';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判，避免底部栏形态反复抽动
  private bottomBounce: boolean = false;
  // 单向累计回拉/推动深度（vp）：方向反转清零对方；累计达果断深度才切换形态
  private pullUp: number = 0;
  private pullDown: number = 0;
  // 首页列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;
  private dataSource: CommandDataSource = new CommandDataSource();
  private weightMap: Map<string, number> = new Map<string, number>();
  private exploreOrder: Command[] = [];
  private scroller: Scroller = new Scroller();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  aboutToAppear(): void {
    this.loadData();
  }

  onLangChanged(): void {
    this.loadData();
  }

  private async fetchData(): Promise<void> {
    // 加载全部命令（含常用与冷门），推荐时按权重分级，常用靠前
    this.allCommands = await CommandRepository.instance.list(this.lang, 0);
    this.totalCount = this.allCommands.length;
    this.weightMap.clear();
    for (const item of COMMON_COMMANDS) {
      if (!this.weightMap.has(item.name)) {
        this.weightMap.set(item.name, item.weight);
      }
    }
    this.categories = this.buildCategories(this.allCommands);
    this.buildExplore();
  }

  private async loadData(): Promise<void> {
    this.loading = true;
    try {
      await this.fetchData();
    } catch (err) {
      this.allCommands = [];
      this.totalCount = 0;
      this.categories = [];
    }
    this.loading = false;
    this.refreshDisplayed();
  }

  // 下拉刷新：重新拉取数据并重排推荐，用下拉控件自身的刷新态反馈
  private async refreshHome(): Promise<void> {
    try {
      await this.fetchData();
    } catch (err) {
      // 失败时保留旧数据
    }
    this.refreshDisplayed();
    this.refreshing = false;
  }

  // 平滑返回顶部（带快速回拉动画，避免瞬间闪现）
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

  // 成为激活页（切 tab / 横滑切板块）：按当前滚动深度重算底部栏形态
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

  // 用已加载的全量命令本地统计分类，避免再打一次数据库
  private buildCategories(cmds: Command[]): CategoryInfo[] {
    const result: CategoryInfo[] = [];
    for (const meta of CATEGORY_L1_META) {
      if (meta.key === CATEGORY_OTHER_KEY) {
        continue;
      }
      let count = 0;
      for (const c of cmds) {
        if (c.category === meta.key) {
          count++;
        }
      }
      if (count > 0) {
        result.push({ key: meta.key, nameZh: meta.nameZh, nameEn: meta.nameEn, count: count, iconText: meta.iconText });
      }
    }
    let other = 0;
    for (const c of cmds) {
      let known = false;
      for (const meta of CATEGORY_L1_META) {
        if (meta.key !== CATEGORY_OTHER_KEY && meta.key === c.category) {
          known = true;
          break;
        }
      }
      if (!known) {
        other++;
      }
    }
    if (other > 0) {
      result.push({ key: CATEGORY_OTHER_KEY, nameZh: '其他', nameEn: 'Uncategorized', count: other, iconText: '其' });
    }
    return result;
  }

  // 生成「探索」推荐顺序：常用命令权重高靠前，冷门命令权重低靠后，两者都有。
  // 叠加每次随机会话抖动，使每次进入顺序不同；不设上限，翻到底可继续出现。
  private buildExplore(): void {
    const scored: ScoredCmd[] = [];
    for (const c of this.allCommands) {
      const w = this.weightMap.get(c.id);
      const base = w === undefined ? 10 : w;
      scored.push({ cmd: c, score: base + Math.random() * 55 });
    }
    scored.sort((a: ScoredCmd, b: ScoredCmd): number => {
      return b.score - a.score;
    });
    const order: Command[] = [];
    for (const s of scored) {
      order.push(s.cmd);
    }
    this.exploreOrder = order;
  }

  private refreshDisplayed(): void {
    let base: Command[] = [];
    if (this.mode === 0) {
      base = this.exploreOrder;
    } else {
      base = this.allCommands.slice();
      base.sort((a: Command, b: Command): number => {
        if (a.packagesUpdated === b.packagesUpdated) {
          return 0;
        }
        return a.packagesUpdated < b.packagesUpdated ? 1 : -1;
      });
    }
    if (this.selectedCategory !== '') {
      const filtered: Command[] = [];
      for (const c of base) {
        if (c.category === this.selectedCategory) {
          filtered.push(c);
        }
      }
      base = filtered;
    }
    // 整个有序列表交给 LazyForEach：滚动到接近底部时框架自动增量渲染下一批。
    this.displayedList = base;
    this.dataSource.setItems(base);
  }

  private categoryMenu(): MenuElement[] {
    const list: MenuElement[] = [];
    list.push({ value: this.t('全部', 'All'), action: () => {
      this.selectedCategory = '';
      this.refreshDisplayed();
    } });
    for (const c of this.categories) {
      const name = this.lang === Lang.ZH ? c.nameZh : c.nameEn;
      const key = c.key;
      list.push({ value: name, action: () => {
        this.selectedCategory = key;
        this.refreshDisplayed();
      } });
    }
    return list;
  }

  private selectedCategoryLabel(): string {
    if (this.selectedCategory === '') {
      return this.t('全部', 'All');
    }
    for (const c of this.categories) {
      if (c.key === this.selectedCategory) {
        return this.lang === Lang.ZH ? c.nameZh : c.nameEn;
      }
    }
    return this.t('全部', 'All');
  }

  private leftLabel(): string {
    // 全部时显示数据库总条数；选中分类时跟随该分类的条数
    let count = this.totalCount;
    if (this.selectedCategory !== '') {
      for (const c of this.categories) {
        if (c.key === this.selectedCategory) {
          count = c.count;
          break;
        }
      }
    }
    return this.t('共 ', '') + `${count}` + this.t(' 条命令', ' commands');
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        this.SegmentRow()
        this.FilterRow()

        if (!this.loading && this.displayedList.length === 0) {
          Text(this.t('暂无命令', 'No commands'))
            .fontSize(14).fontColor(this.colors().text3)
            .width('100%').textAlign(TextAlign.Center)
            .padding({ top: 60 })
        }

        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: 0, scroller: this.scroller }) {
            LazyForEach(this.dataSource, (cmd: Command) => {
              ListItem() {
                CommandCard({ cmd: cmd })
              }
            }, (cmd: Command) => `${cmd.id}_${this.lang}`)
            ListItem() {
              Row().width('100%').height(this.tabListTail)
            }
          }
          .width('100%').height('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .cachedCount(6)
          .onScroll(() => { this.onListScroll(); })
          .onReachEnd(() => { this.bottomBounce = true; })
          .onScrollStop(() => { this.bottomBounce = false; this.pullUp = 0; this.pullDown = 0; })
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => { this.refreshHome(); })
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)

      // 首次加载/首次初始化数据库时的提示，避免用户误以为卡死
      if (this.loading) {
        Column({ space: 14 }) {
          LoadingProgress().width(52).height(52).color(this.colors().accent)
          Text(this.t('正在加载数据库…', 'Loading database…'))
            .fontSize(14).fontColor(this.colors().text2)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(Ui.a(this.colors().bg, 0.88))
      }
    }
    .width('100%').height('100%')
  }

  @Builder
  SegmentRow() {
    Row({ space: 10 }) {
      Text(this.t('探索', 'Explore'))
        .fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(this.mode === 0 ? '#FFFFFF' : this.colors().text2)
        .padding({ left: 22, right: 22, top: 10, bottom: 10 })
        .backgroundColor(this.mode === 0 ? this.colors().accent : this.colors().surface)
        .borderRadius(999)
        .border({ width: 1, color: this.mode === 0 ? this.colors().accent : this.colors().border })
        .onClick(() => {
          this.mode = 0;
          this.buildExplore();
          this.refreshDisplayed();
        })

      Text(this.t('最新', 'Latest'))
        .fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(this.mode === 1 ? '#FFFFFF' : this.colors().text2)
        .padding({ left: 22, right: 22, top: 10, bottom: 10 })
        .backgroundColor(this.mode === 1 ? this.colors().accent : this.colors().surface)
        .borderRadius(999)
        .border({ width: 1, color: this.mode === 1 ? this.colors().accent : this.colors().border })
        .onClick(() => {
          this.mode = 1;
          this.refreshDisplayed();
        })

      Blank()
    }
    .width('100%').padding({ left: 16, right: 16, top: 10, bottom: 4 })
  }

  @Builder
  FilterRow() {
    Row() {
      Text(this.leftLabel())
        .fontSize(13).fontColor(this.colors().text3)
      Blank()
      Row({ space: 4 }) {
        Text(this.selectedCategoryLabel())
          .fontSize(13).fontColor(this.colors().text1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(12).fontColor([this.colors().text2])
      }
      .padding({ left: 14, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.colors().surface)
      .borderRadius(999)
      .border({ width: 1, color: this.colors().border })
      .bindMenu(this.categoryMenu())
    }
    .width('100%').padding({ left: 16, right: 16, top: 8, bottom: 10 })
  }
}
