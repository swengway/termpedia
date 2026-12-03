import { Command } from '../model/Command';
import { CommandRepository } from '../data/CommandRepository';
import { CommandCard } from './CommandCard';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { CategoryInfo, CATEGORY_L1_META, CATEGORY_OTHER_KEY } from '../common/Categories';
import { CommandDataSource } from '../common/CommandDataSource';
import { COMMON_COMMANDS } from '../common/Recommend';
import { MenuButton } from './AppDrawer';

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
  @State searchResults: Command[] = [];
  @State searchText: string = '';
  @State searchOpen: boolean = false;
  @State loading: boolean = true;
  @State mode: number = 0;              // 0 = 探索, 1 = 最新
  @State selectedCategory: string = ''; // '' = 全部
  @State categories: CategoryInfo[] = [];
  @State history: string[] = [];
  @State refreshing: boolean = false;
  @State showBackTop: boolean = false;
  @StorageProp('topInset') topInset: number = 0;
  private searchTimer: number = -1;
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
    this.loadHistory();
  }

  onLangChanged(): void {
    this.loadData();
    this.loadHistory();
    if (this.searchText.trim() !== '') {
      this.runSearch();
    }
  }

  private searching(): boolean {
    return this.searchText.trim() !== '';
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
    if (this.searching()) {
      this.displayedList = this.searchResults;
      this.dataSource.setItems(this.displayedList);
      return;
    }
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

  private scheduleSearch(): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => {
      this.runSearch();
    }, 250);
  }

  private async runSearch(): Promise<void> {
    const kw = this.searchText.trim();
    if (kw === '') {
      this.searchResults = [];
      this.refreshDisplayed();
      return;
    }
    try {
      this.searchResults = await CommandRepository.instance.search(kw, this.lang, 100);
    } catch (err) {
      this.searchResults = [];
    }
    this.refreshDisplayed();
    // 搜索结果就绪后立即回到顶部，把最相关的结果第一时间呈现给用户
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private async submitSearch(value: string): Promise<void> {
    const kw = value.trim();
    if (kw === '') {
      return;
    }
    clearTimeout(this.searchTimer);
    await this.runSearch();
    try {
      await CommandRepository.instance.addHistory(kw);
      await this.loadHistory();
    } catch (err) {
      console.error('保存搜索历史失败');
    }
  }

  private async loadHistory(): Promise<void> {
    try {
      this.history = await CommandRepository.instance.listHistory(10);
    } catch (err) {
      this.history = [];
    }
  }

  private async clearHistory(): Promise<void> {
    try {
      await CommandRepository.instance.clearHistory();
      this.history = [];
    } catch (err) {
      console.error('清除搜索历史失败');
    }
  }

  private useHistory(kw: string): void {
    this.searchText = kw;
    this.runSearch();
  }

  private closeSearch(): void {
    this.searchOpen = false;
    this.searchText = '';
    this.searchResults = [];
    this.refreshDisplayed();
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
    if (this.searching()) {
      return `${this.t('搜索结果', 'Results')} ${this.displayedList.length}`;
    }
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
        if (this.searchOpen) {
          this.SearchBarRow()
        } else {
          this.TitleRow()
        }

        if (!this.searchOpen) {
          this.SegmentRow()
          this.FilterRow()
        } else if (this.searching()) {
          this.ResultHeader()
        } else if (this.history.length > 0) {
          this.HistoryBlock()
        }

        if (!this.loading && this.displayedList.length === 0) {
          Text(this.searching() ? this.t('没有找到相关命令', 'No results') : this.t('暂无命令', 'No commands'))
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
              Row().width('100%').height(104)
            }
          }
          .width('100%').height('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .cachedCount(6)
          .onScrollIndex((first: number, last: number, center: number) => {
            this.showBackTop = first > 2;
          })
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => { this.refreshHome(); })
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset })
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

      // 返回顶部：脱离顶部后从右下角淡入（体积较小，不遮挡内容），点击平滑回顶
      if (this.showBackTop) {
        Stack() {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(16).fontColor([this.colors().accent])
        }
        .width(40).height(40).borderRadius(20)
        .backgroundColor(this.colors().surface)
        .border({ width: 1, color: this.colors().border })
        .shadow({ radius: 14, color: Ui.a('#000000', this.isDark ? 0.5 : 0.15), offsetX: 0, offsetY: 6 })
        .margin({ right: 16, bottom: 96 })
        .transition(TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.6, y: 0.6 }))
          .combine(TransitionEffect.translate({ x: 0, y: 24 }))
          .animation({ duration: 220, curve: Curve.Friction }))
        .onClick(() => { this.scrollToTop(); })
      }
    }
    .width('100%').height('100%')
  }

  @Builder
  TitleRow() {
    Row({ space: 12 }) {
      MenuButton()
      Text(this.t('首页', 'Home'))
        .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      Blank()
      Stack() {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(20).fontColor([this.colors().text1])
      }
      .width(46).height(46).borderRadius(23)
      .backgroundColor(this.colors().surface)
      .shadow({ radius: 12, color: Ui.a('#000000', this.isDark ? 0.4 : 0.10), offsetX: 0, offsetY: 4 })
      .onClick(() => { this.searchOpen = true; })
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 6 })
  }

  @Builder
  SearchBarRow() {
    Row({ space: 10 }) {
      Search({
        value: $$this.searchText,
        placeholder: this.t('搜索命令，如 ls / grep / systemctl', 'Search: ls / grep / systemctl')
      })
        .layoutWeight(1).height(46)
        .backgroundColor(this.colors().surface)
        .borderRadius(23)
        .placeholderColor(this.colors().text3)
        .onChange((v: string) => { this.scheduleSearch(); })
        .onSubmit((v: string) => { this.submitSearch(v); })

      Text(this.t('取消', 'Cancel'))
        .fontSize(15).fontColor(this.colors().accent)
        .onClick(() => { this.closeSearch(); })
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 6 })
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

  @Builder
  ResultHeader() {
    Row() {
      Text(this.leftLabel())
        .fontSize(13).fontColor(this.colors().text3)
      Blank()
    }
    .width('100%').padding({ left: 16, right: 16, top: 10, bottom: 6 })
  }

  @Builder
  HistoryBlock() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('搜索历史', 'Search history'))
          .fontSize(12).fontColor(this.colors().text3)
        Blank()
        Text(this.t('清除', 'Clear'))
          .fontSize(12).fontColor(this.colors().text3)
          .onClick(() => { this.clearHistory(); })
      }.width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.history, (kw: string) => {
          Text(kw)
            .fontSize(13).fontColor(this.colors().text2).fontFamily('monospace')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .margin({ right: 8, bottom: 8 })
            .onClick(() => { this.useHistory(kw); })
        }, (kw: string) => kw)
      }.width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16, top: 10 })
  }
}
