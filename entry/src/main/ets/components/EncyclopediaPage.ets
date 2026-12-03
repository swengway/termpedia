import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import {
  PldbSummary, PLDB_TAG_META, PLDB_OTHER_TAG, pldbTagLabel, pldbIsKnownTag
} from '../model/Pldb';
import { PldbRepository } from '../data/PldbRepository';
import { PldbDataSource } from '../common/PldbDataSource';
import { PldbCard } from './PldbCard';
import { MenuButton } from './AppDrawer';

interface PldbTagChip {
  key: string;
  count: number;
}

@Component
export struct EncyclopediaPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @StorageProp('topInset') topInset: number = 0;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State loading: boolean = true;
  @State all: PldbSummary[] = [];
  @State chips: PldbTagChip[] = [];
  @State selectedTag: string = '';    // '' = 全部
  @State sortMode: number = 0;        // 0 热门 / 1 最新诞生 / 2 名称
  @State searchText: string = '';
  @State searchOpen: boolean = false;
  @State searchResults: PldbSummary[] = [];
  @State showBackTop: boolean = false;
  @State totalCount: number = 0;

  private searchTimer: number = -1;
  private dataSource: PldbDataSource = new PldbDataSource();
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

  private onLangChanged(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    this.loading = true;
    try {
      // 首次启动时后台导入（指纹增量），这里等待就绪后一次性载入全量轻量行
      await PldbRepository.instance.ready();
      this.all = await PldbRepository.instance.listSummaries(this.lang);
      this.totalCount = this.all.length;
      this.chips = this.buildChips(this.all);
    } catch (err) {
      this.all = [];
      this.totalCount = 0;
      this.chips = [];
    }
    this.loading = false;
    if (this.searching()) {
      this.runSearch();
    } else {
      this.refreshDisplayed();
    }
  }

  // 分类 chips：已知 primaryTag 按元数据顺序 + 未知归入"其他"
  private buildChips(list: PldbSummary[]): PldbTagChip[] {
    const counts: Map<string, number> = new Map<string, number>();
    for (const s of list) {
      const key: string = pldbIsKnownTag(s.primaryTag) ? s.primaryTag : PLDB_OTHER_TAG;
      const old: number | undefined = counts.get(key);
      counts.set(key, old === undefined ? 1 : old + 1);
    }
    const result: PldbTagChip[] = [];
    for (const meta of PLDB_TAG_META) {
      const c: number | undefined = counts.get(meta.key);
      if (c !== undefined && c > 0) {
        result.push({ key: meta.key, count: c });
      }
    }
    const other: number | undefined = counts.get(PLDB_OTHER_TAG);
    if (other !== undefined && other > 0) {
      result.push({ key: PLDB_OTHER_TAG, count: other });
    }
    return result;
  }

  private chipLabel(key: string): string {
    if (key === PLDB_OTHER_TAG) {
      return this.t('其他', 'Other');
    }
    return pldbTagLabel(key, this.lang);
  }

  private searching(): boolean {
    return this.searchText.trim() !== '';
  }

  private sortList(list: PldbSummary[]): PldbSummary[] {
    const arr: PldbSummary[] = list.slice();
    if (this.sortMode === 1) {
      // 最新诞生：年份倒序，未知年份沉底
      arr.sort((a: PldbSummary, b: PldbSummary): number => {
        if (a.appeared === b.appeared) {
          return a.rank - b.rank;
        }
        if (a.appeared === 0) {
          return 1;
        }
        if (b.appeared === 0) {
          return -1;
        }
        return b.appeared - a.appeared;
      });
    } else if (this.sortMode === 2) {
      arr.sort((a: PldbSummary, b: PldbSummary): number => {
        const an: string = a.name.toLowerCase();
        const bn: string = b.name.toLowerCase();
        if (an === bn) {
          return a.rank - b.rank;
        }
        return an < bn ? -1 : 1;
      });
    } else {
      arr.sort((a: PldbSummary, b: PldbSummary): number => a.rank - b.rank);
    }
    return arr;
  }

  private matchTag(s: PldbSummary): boolean {
    if (this.selectedTag === '') {
      return true;
    }
    if (this.selectedTag === PLDB_OTHER_TAG) {
      return !pldbIsKnownTag(s.primaryTag);
    }
    return s.primaryTag === this.selectedTag;
  }

  private refreshDisplayed(): void {
    if (this.searching()) {
      this.dataSource.setItems(this.searchResults);
      return;
    }
    const filtered: PldbSummary[] = [];
    for (const s of this.all) {
      if (this.matchTag(s)) {
        filtered.push(s);
      }
    }
    this.dataSource.setItems(this.sortList(filtered));
  }

  private scheduleSearch(): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => {
      this.runSearch();
    }, 250);
  }

  // 全内存本地搜索：id / 名称 / 别名 / 创建者，按相关性排序展示
  private runSearch(): void {
    const kw: string = this.searchText.trim().toLowerCase();
    if (kw === '') {
      this.searchResults = [];
      this.refreshDisplayed();
      return;
    }
    const out: PldbSummary[] = [];
    const scores: number[] = [];
    for (const s of this.all) {
      const sc: number = this.scoreMatch(s, kw);
      if (sc > 0) {
        out.push(s);
        scores.push(sc);
      }
    }
    // 相关性优先，同分按热度（rank）排序
    const order: number[] = [];
    for (let i = 0; i < out.length; i++) {
      order.push(i);
    }
    order.sort((a: number, b: number): number => {
      if (scores[a] !== scores[b]) {
        return scores[b] - scores[a];
      }
      return out[a].rank - out[b].rank;
    });
    const ranked: PldbSummary[] = [];
    for (const i of order) {
      ranked.push(out[i]);
    }
    this.searchResults = ranked;
    this.refreshDisplayed();
    // 搜索结果就绪后立即回到顶部，把最相关的结果第一时间呈现给用户
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  // 关键词相关性打分：分值越高越相关，0 = 不匹配。
  // 短关键词（≤2 字符）只保留精确/前缀/别名/词边界命中，避免 "js" 之类匹配出大量无关条目
  private scoreMatch(s: PldbSummary, kw: string): number {
    const id: string = s.id.toLowerCase();
    const name: string = s.name.toLowerCase();
    const aka: string = s.aka.toLowerCase();
    const creators: string = s.creators.toLowerCase();
    if (name === kw || id === kw) {
      return 100;
    }
    if (name.indexOf(kw) === 0 || id.indexOf(kw) === 0) {
      return 90;
    }
    if (this.akaMatch(aka, kw)) {
      return 80;
    }
    if (this.wordHit(name, kw) || this.wordHit(aka, kw)) {
      return 70;
    }
    if (this.wordHit(creators, kw)) {
      return 55;
    }
    if (kw.length <= 2) {
      return 0;
    }
    if (name.indexOf(kw) >= 0 || id.indexOf(kw) >= 0 || aka.indexOf(kw) >= 0) {
      return 40;
    }
    if (creators.indexOf(kw) >= 0) {
      return 25;
    }
    return 0;
  }

  // 别名（逗号分隔）中存在整体等于或以关键词开头的别名
  private akaMatch(aka: string, kw: string): boolean {
    if (aka === '' || kw === '') {
      return false;
    }
    const parts: string[] = aka.split(',');
    for (const p of parts) {
      const t: string = p.trim();
      if (t === kw || t.indexOf(kw) === 0) {
        return true;
      }
    }
    return false;
  }

  // 词边界命中：关键词前后都不是字母/数字（如 "rust script" 搜 "script"）
  private wordHit(text: string, kw: string): boolean {
    if (text === '' || kw === '') {
      return false;
    }
    let idx: number = text.indexOf(kw);
    while (idx >= 0) {
      const beforeOk: boolean = idx === 0 || !this.isWordChar(text.charAt(idx - 1));
      const end: number = idx + kw.length;
      const afterOk: boolean = end >= text.length || !this.isWordChar(text.charAt(end));
      if (beforeOk && afterOk) {
        return true;
      }
      idx = text.indexOf(kw, idx + 1);
    }
    return false;
  }

  private isWordChar(c: string): boolean {
    return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9');
  }

  private closeSearch(): void {
    this.searchOpen = false;
    this.searchText = '';
    this.searchResults = [];
    this.refreshDisplayed();
  }

  private scrollToTop(): void {
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  private sortMenu(): MenuElement[] {
    const list: MenuElement[] = [];
    list.push({
      value: this.t('热门排序', 'Trending'),
      action: () => {
        this.sortMode = 0;
        this.refreshDisplayed();
      }
    });
    list.push({
      value: this.t('最新诞生', 'Newest'),
      action: () => {
        this.sortMode = 1;
        this.refreshDisplayed();
      }
    });
    list.push({
      value: this.t('名称排序', 'By name'),
      action: () => {
        this.sortMode = 2;
        this.refreshDisplayed();
      }
    });
    return list;
  }

  private sortLabel(): string {
    if (this.sortMode === 1) {
      return this.t('最新诞生', 'Newest');
    }
    if (this.sortMode === 2) {
      return this.t('名称排序', 'By name');
    }
    return this.t('热门排序', 'Trending');
  }

  private resultCount(): number {
    if (this.searching()) {
      return this.searchResults.length;
    }
    if (this.selectedTag === '') {
      return this.totalCount;
    }
    for (const chip of this.chips) {
      if (chip.key === this.selectedTag) {
        return chip.count;
      }
    }
    return this.totalCount;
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
          this.TagChipRow()
          this.FilterRow()
        } else {
          this.ResultHeader()
        }

        if (!this.loading && this.dataSource.totalCount() === 0) {
          Text(this.searching()
            ? this.t('没有找到相关条目', 'No results')
            : this.t('暂无数据', 'No data'))
            .fontSize(14).fontColor(this.colors().text3)
            .width('100%').textAlign(TextAlign.Center)
            .padding({ top: 60 })
        }

        List({ space: 0, scroller: this.scroller }) {
          LazyForEach(this.dataSource, (item: PldbSummary) => {
            ListItem() {
              PldbCard({ item: item })
            }
          }, (item: PldbSummary) => `${item.id}_${this.lang}_${this.sortMode}`)

          // 列表尾注：提醒数据来源与可能的时效滞后
          ListItem() {
            Text(this.t('数据来自开源社区 PLDB，部分条目可能滞后于上游',
              'Data from the open-source PLDB; some entries may lag behind upstream'))
              .fontSize(11.5)
              .fontColor(this.colors().text3)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 4 })
          }

          ListItem() {
            Row().width('100%').height(104)
          }
        }
        .width('100%').height('100%')
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
        .cachedCount(6)
        .onScrollIndex((first: number) => {
          this.showBackTop = first > 2;
        })
        .layoutWeight(1)
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset })
      .backgroundColor(this.colors().bg)

      // 首次导入/加载时的提示，避免用户误以为卡死
      if (this.loading) {
        Column({ space: 14 }) {
          LoadingProgress().width(52).height(52).color(this.colors().accent)
          Text(this.t('正在准备百科数据…', 'Preparing encyclopedia…'))
            .fontSize(14).fontColor(this.colors().text2)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(Ui.a(this.colors().bg, 0.88))
      }

      // 返回顶部：脱离顶部后从右下角淡入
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
      Text(this.t('百科', 'Encyclopedia'))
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
        placeholder: this.t('搜索语言、别名或作者', 'Search language, alias or creator')
      })
        .layoutWeight(1).height(46)
        .backgroundColor(this.colors().surface)
        .borderRadius(23)
        .placeholderColor(this.colors().text3)
        .onChange(() => { this.scheduleSearch(); })
        .onSubmit(() => { this.runSearch(); })

      Text(this.t('取消', 'Cancel'))
        .fontSize(15).fontColor(this.colors().accent)
        .onClick(() => { this.closeSearch(); })
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 6 })
  }

  @Builder
  TagChipRow() {
    Scroll() {
      Row({ space: 8 }) {
        this.TagChip('', this.t('全部', 'All'), this.totalCount)
        ForEach(this.chips, (chip: PldbTagChip) => {
          this.TagChip(chip.key, this.chipLabel(chip.key), chip.count)
        }, (chip: PldbTagChip) => `${chip.key}_${chip.count}_${this.lang}`)
      }
      .padding({ left: 16, right: 16 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .margin({ top: 10 })
  }

  @Builder
  TagChip(key: string, label: string, count: number) {
    Text(`${label} ${count}`)
      .fontSize(13)
      .fontWeight(this.selectedTag === key ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.selectedTag === key ? '#FFFFFF' : this.colors().text2)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(this.selectedTag === key ? this.colors().accent : this.colors().surface)
      .borderRadius(999)
      .border({
        width: 1,
        color: this.selectedTag === key ? this.colors().accent : this.colors().border
      })
      .onClick(() => {
        Haptic.tap();
        this.selectedTag = key;
        this.refreshDisplayed();
      })
  }

  @Builder
  FilterRow() {
    Row() {
      Text(this.t('共 ', '') + `${this.resultCount()}` + this.t(' 个条目', ' entries'))
        .fontSize(13).fontColor(this.colors().text3)
      Blank()
      Row({ space: 4 }) {
        Text(this.sortLabel())
          .fontSize(13).fontColor(this.colors().text1).maxLines(1)
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(12).fontColor([this.colors().text2])
      }
      .padding({ left: 14, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.colors().surface)
      .borderRadius(999)
      .border({ width: 1, color: this.colors().border })
      .bindMenu(this.sortMenu())
    }
    .width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }

  @Builder
  ResultHeader() {
    Row() {
      Text(this.t('搜索结果', 'Results') + ` ${this.searchResults.length}`)
        .fontSize(13).fontColor(this.colors().text3)
      Blank()
    }
    .width('100%').padding({ left: 16, right: 16, top: 10, bottom: 6 })
  }
}
