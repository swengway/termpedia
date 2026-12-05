import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import {
  PldbSummary, PLDB_TAG_META, PLDB_OTHER_TAG, pldbTagLabel, pldbIsKnownTag
} from '../model/Pldb';
import { PldbRepository } from '../data/PldbRepository';
import { PldbDataSource } from '../common/PldbDataSource';
import { PldbCard } from './PldbCard';
import { MorphBarLogic } from './MorphTabBar';

interface PldbTagChip {
  key: string;
  count: number;
}

@Component
export struct EncyclopediaPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State loading: boolean = true;
  @State all: PldbSummary[] = [];
  @State chips: PldbTagChip[] = [];
  @State selectedTag: string = '';    // '' = 全部
  @State sortMode: number = 0;        // 0 热门 / 1 最新诞生 / 2 名称
  @State totalCount: number = 0;
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'ency';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判，避免底部栏形态反复抽动
  private bottomBounce: boolean = false;
  // 单向累计回拉/推动深度（vp）：方向反转清零对方；累计达果断深度才切换形态
  private pullUp: number = 0;
  private pullDown: number = 0;
  // 列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;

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
      // 预置库就绪后一次性载入全量轻量行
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
    this.refreshDisplayed();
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
    const filtered: PldbSummary[] = [];
    for (const s of this.all) {
      if (this.matchTag(s)) {
        filtered.push(s);
      }
    }
    this.dataSource.setItems(this.sortList(filtered));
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
        this.TagChipRow()
        this.FilterRow()

        if (!this.loading && this.dataSource.totalCount() === 0) {
          Text(this.t('暂无数据', 'No data'))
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
        .layoutWeight(1)
      }
      .width('100%').height('100%')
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
    }
    .width('100%').height('100%')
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
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Start)
    .width('100%')
    .margin({ top: 10 })
  }

  @Builder
  TagChip(key: string, label: string, count: number) {
    // 「全部」直接读 this.totalCount：@Builder 按值传参不会随状态刷新，
    // 首帧数据未加载时 count 为 0，会被固化成"全部 0"
    Text(`${label} ${key === '' ? this.totalCount : count}`)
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
}
