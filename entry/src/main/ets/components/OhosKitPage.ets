import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { OhosDoc } from '../model/Ohos';
import { OhosRepository } from '../data/OhosRepository';

// 文档视图：标题预解析（模块/类名/徽标），避免 ForEach 内重复解析
interface DocView {
  doc: OhosDoc;
  base: string;      // 标题主体（截掉首个 ' (' 之后）
  rowText: string;   // 行主文本：类名 / 模块末段 / 原标题主体
  groupKey: string;  // 分组键：@模块路径 / '·standalone' / '·cat:<fileType>'
}

// 分组结果
interface DocGroup {
  key: string;
  label: string;
  isModule: boolean; // true = @ohos.* 模块路径（等宽字体展示）
  views: DocView[];
}

// 分类分段
interface CatSeg {
  cat: string;   // '' = 全部
  count: number;
}

const GROUP_STANDALONE: string = '·standalone';

/**
 * 某 Kit 下的 OpenHarmony 文档列表（NavDestination 'OhosKit'，参数 = kit id）。
 *
 * 三级组织（全部用现有字段，不改数据）：
 * 1. 分类分段条：全部 / ArkTS API / C API / 错误码…（category 字段，按数量排序）；
 * 2. 模块分组折叠：'@ohos.*' 标题剥尾部大写段派生模块路径
 *    （@ohos.app.ability.UIAbility → 模块 @ohos.app.ability，类 UIAbility），
 *    非模块式标题归「独立接口」，C API/错误码各自成组；仅一组时平铺不显示组头；
 * 3. Kit 内搜索：标题/描述过滤，搜索时平铺命中结果。
 * 徽标化：isSystemApi → [系统接口]，isDeprecated → [废弃]，替代重复感强的标题后缀。
 */
@Component
export struct OhosKitPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：列表滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;

  @State loaded: boolean = false;
  @State kitId: string = '';
  @State kitDisplay: string = '';
  @State views: DocView[] = [];
  @State selectedCat: string = '';          // '' = 全部
  @State search: string = '';
  @State expandedGroups: string[] = [];     // 展开中的分组键
  @State pressedId: string = '';

  private swipeBlocked(): boolean {
    return this.swipeActive || (Date.now() - this.swipeEndAt) < 400;
  }

  private colors() {
    return Ui.colors(this.isDark);
  }

  private t(zh: string, en: string): string {
    return Ui.t(this.lang, zh, en);
  }

  private onLangChanged(): void {
    if (this.kitId !== '') {
      this.loadDocs();
    }
  }

  private async loadDocs(): Promise<void> {
    this.loaded = false;
    this.search = '';
    this.selectedCat = '';
    this.expandedGroups = [];
    try {
      const docs: OhosDoc[] = await OhosRepository.instance.listDocs(this.kitId, this.lang);
      const views: DocView[] = [];
      for (const doc of docs) {
        views.push(this.buildView(doc));
      }
      views.sort((a: DocView, b: DocView): number => {
        return a.base < b.base ? -1 : 1;
      });
      this.views = views;
      this.kitDisplay = docs.length > 0 && docs[0].kitDisplay !== ''
        ? docs[0].kitDisplay : this.kitId;
      // 默认展开最大分组
      const groups: DocGroup[] = this.groupsOf(views);
      if (groups.length > 1) {
        this.expandedGroups = [groups[0].key];
      }
    } catch (err) {
      this.views = [];
    }
    this.loaded = true;
  }

  // 标题预解析：分组键 + 行主文本
  private buildView(doc: OhosDoc): DocView {
    const title: string = doc.title;
    const parenIdx: number = title.indexOf(' (');
    const base: string = parenIdx > 0 ? title.substring(0, parenIdx) : title;
    let groupKey: string = `·cat:${doc.fileType}`;
    let rowText: string = base;
    if (doc.fileType === 'arkts' && base.startsWith('@')) {
      const segs: string[] = base.split('.');
      const last: string = segs.length > 0 ? segs[segs.length - 1] : '';
      if (segs.length >= 3 && last.length > 0 && this.startsWithUpper(last)) {
        // @ohos.app.ability.UIAbility → 模块 @ohos.app.ability，行文本 UIAbility
        groupKey = segs.slice(0, segs.length - 1).join('.');
        rowText = last;
      } else {
        // 模块级文档（@ohos.rpc）：整串为模块，行文本取末段
        groupKey = base;
        rowText = last;
      }
    } else if (doc.fileType === 'arkts') {
      // 无 @ 前缀的独立类/接口文档（AbilityInfo、BundleInfo…）
      groupKey = GROUP_STANDALONE;
    }
    return { doc: doc, base: base, rowText: rowText, groupKey: groupKey };
  }

  private startsWithUpper(s: string): boolean {
    const c: string = s.charAt(0);
    return c >= 'A' && c <= 'Z';
  }

  // ===== 过滤 / 分组（build 中按当前 state 重算）=====

  // 分类分段：全部 + 各 category（按数量降序）
  private segments(): CatSeg[] {
    const byCat: Map<string, number> = new Map<string, number>();
    for (const v of this.views) {
      const key: string = v.doc.category !== '' ? v.doc.category
        : this.t('其他', 'Other');
      const n: number | undefined = byCat.get(key);
      byCat.set(key, n === undefined ? 1 : n + 1);
    }
    const segs: CatSeg[] = [{ cat: '', count: this.views.length }];
    byCat.forEach((count: number, cat: string) => {
      segs.push({ cat: cat, count: count });
    });
    segs.sort((a: CatSeg, b: CatSeg): number => {
      if (a.cat === '') {
        return -1;
      }
      if (b.cat === '') {
        return 1;
      }
      return b.count - a.count;
    });
    return segs;
  }

  // 当前分段 + 搜索过滤后的视图列表
  private currentViews(): DocView[] {
    const kw: string = this.search.trim().toLowerCase();
    const out: DocView[] = [];
    for (const v of this.views) {
      if (this.selectedCat !== '') {
        const cat: string = v.doc.category !== '' ? v.doc.category : this.t('其他', 'Other');
        if (cat !== this.selectedCat) {
          continue;
        }
      }
      if (kw !== '') {
        const hay: string = `${v.base}\n${v.doc.description}`.toLowerCase();
        if (hay.indexOf(kw) < 0) {
          continue;
        }
      }
      out.push(v);
    }
    return out;
  }

  // 分组：模块路径 / 独立接口 / 按 fileType 单组；组内按行文本排序，组间按数量降序
  private groupsOf(views: DocView[]): DocGroup[] {
    const byKey: Map<string, DocGroup> = new Map<string, DocGroup>();
    for (const v of views) {
      let group: DocGroup | undefined = byKey.get(v.groupKey);
      if (group === undefined) {
        group = {
          key: v.groupKey,
          label: this.groupLabel(v),
          isModule: v.groupKey.startsWith('@'),
          views: []
        };
        byKey.set(v.groupKey, group);
      }
      group.views.push(v);
    }
    const groups: DocGroup[] = [];
    byKey.forEach((g: DocGroup) => {
      g.views.sort((a: DocView, b: DocView): number => {
        return a.rowText < b.rowText ? -1 : 1;
      });
      groups.push(g);
    });
    groups.sort((a: DocGroup, b: DocGroup): number => {
      if (a.views.length !== b.views.length) {
        return b.views.length - a.views.length;
      }
      return a.label < b.label ? -1 : 1;
    });
    return groups;
  }

  private groupLabel(v: DocView): string {
    if (v.groupKey === GROUP_STANDALONE) {
      return this.t('独立接口', 'Standalone interfaces');
    }
    if (v.groupKey.startsWith('·cat:')) {
      const cat: string = v.doc.category;
      return cat !== '' ? cat : this.t('其他', 'Other');
    }
    return v.groupKey;
  }

  // 平铺模式：搜索命中或仅一个分组时不显示组头
  private isFlatMode(): boolean {
    if (this.search.trim() !== '') {
      return true;
    }
    return this.groupsOf(this.currentViews()).length <= 1;
  }

  private isExpanded(key: string): boolean {
    return this.expandedGroups.indexOf(key) >= 0;
  }

  private toggleGroup(key: string): void {
    const idx: number = this.expandedGroups.indexOf(key);
    if (idx >= 0) {
      this.expandedGroups.splice(idx, 1);
    } else {
      this.expandedGroups.push(key);
    }
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()
        if (!this.loaded) {
          Column({ space: 12 }) {
            LoadingProgress().width(38).height(38).color(this.colors().accent)
          }
          .width('100%').layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          this.SegmentStrip()
          this.SearchBox()
          Scroll() {
            Column() {
              if (this.isFlatMode()) {
                ForEach(this.currentViews(), (v: DocView) => {
                  this.DocRow(v)
                }, (v: DocView) => `${v.doc.id}_${this.lang}_${this.selectedCat}`)
              } else {
                ForEach(this.groupsOf(this.currentViews()), (group: DocGroup) => {
                  this.GroupBlock(group)
                }, (group: DocGroup) => `${group.key}_${group.views.length}_${this.isExpanded(group.key)}_${this.selectedCat}`)
              }
              Row().width('100%').height(this.safeBottom + 12)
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
        }
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset })
      .backgroundColor(this.colors().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((ctx: NavDestinationContext) => {
      const p = ctx.pathInfo.param as string;
      if (typeof p === 'string' && p !== '') {
        this.kitId = p;
      }
      this.loadDocs();
    })
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text('‹').fontSize(28).fontColor(this.colors().text1)
      }
      .width(38).height(38).borderRadius(10)
      .onClick(() => {
        Haptic.tap();
        this.pathStack.pop();
      })

      Text(this.kitDisplay !== '' ? this.kitDisplay : this.kitId)
        .fontSize(17).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent)
        .layoutWeight(1).textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row().width(38).height(38)
    }
    .width('100%').height(56)
    .padding({ left: 8, right: 8 })
  }

  // 分类分段条：全部 / ArkTS API / C API / 错误码…（数量徽标），吸顶
  @Builder
  SegmentStrip() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.segments(), (seg: CatSeg) => {
          Text(`${seg.cat === '' ? this.t('全部', 'All') : seg.cat} ${seg.count}`)
            .fontSize(12.5)
            .fontWeight(this.selectedCat === seg.cat ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selectedCat === seg.cat ? '#FFFFFF' : this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.selectedCat === seg.cat ? this.colors().accent : this.colors().surface)
            .borderRadius(999)
            .border({
              width: 1,
              color: this.selectedCat === seg.cat ? this.colors().accent : this.colors().border
            })
            .onClick(() => {
              Haptic.tap();
              const cat: string = seg.cat;
              // 重选当前段 = 取消回「全部」
              if (this.selectedCat === cat && cat !== '') {
                this.selectedCat = '';
              } else {
                this.selectedCat = cat;
              }
            })
        }, (seg: CatSeg) => `${seg.cat}_${seg.count}_${this.selectedCat}_${this.lang}`)
      }
      .padding({ left: Ui.padPage, right: Ui.padPage })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Start)
    .width('100%')
    .margin({ bottom: 8 })
  }

  // Kit 内搜索框
  @Builder
  SearchBox() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(17).fontColor([this.colors().text3])
      TextInput({
        placeholder: this.t('在本 Kit 内搜索文档…', 'Search in this kit…'),
        text: this.search
      })
        .layoutWeight(1)
        .height(38)
        .backgroundColor(this.colors().surface)
        .borderRadius(10)
        .placeholderColor(this.colors().text3)
        .fontColor(this.colors().text1)
        .fontSize(13)
        .padding({ left: 8, right: 8 })
        .onChange((v: string) => {
          this.search = v;
        })
      if (this.search !== '') {
        Text(this.t('清除', 'Clear'))
          .fontSize(12.5).fontColor(this.colors().accent)
          .onClick(() => {
            this.search = '';
          })
      }
    }
    .width('100%')
    .padding({ left: Ui.padPage, right: Ui.padPage })
    .margin({ bottom: Ui.gapM })
  }

  // 分组块：可折叠组头 + 展开的文档行
  @Builder
  GroupBlock(group: DocGroup) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row()
          .width(4).height(13).borderRadius(2)
          .backgroundColor(this.colors().accent)
        Text(group.label)
          .fontSize(13).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text2)
          .fontFamily(group.isModule ? 'monospace' : 'default')
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${group.views.length}`)
          .fontSize(12).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent).fontFamily('monospace')
        Text(this.isExpanded(group.key) ? '▾' : '▸')
          .fontSize(13).fontColor(this.colors().text3)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 9, bottom: 9 })
      .backgroundColor(this.colors().surface2)
      .borderRadius(10)
      .onClick(() => {
        Haptic.tap();
        animateTo({ duration: 180, curve: Curve.Friction }, () => {
          this.toggleGroup(group.key);
        });
      })

      if (this.isExpanded(group.key)) {
        ForEach(group.views, (v: DocView) => {
          this.DocRow(v)
        }, (v: DocView) => `${v.doc.id}_${this.lang}_${this.selectedCat}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: Ui.gapM })
  }

  @Builder
  DocRow(v: DocView) {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Text(v.rowText)
          .fontSize(13.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1).fontFamily('monospace')
          .layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (v.doc.isSystemApi) {
          this.MiniBadge(this.t('系统接口', 'System'), this.colors().text2, this.colors().surface2)
        }
        if (v.doc.isDeprecated) {
          this.MiniBadge(this.t('废弃', 'Dep.'), this.colors().amber, this.colors().amberBg)
        }
        if (v.doc.apiCount > 0) {
          Text(`${v.doc.apiCount}`)
            .fontSize(11).fontColor(this.colors().text3).fontFamily('monospace')
        }
      }.width('100%')

      if (v.doc.description !== '') {
        Text(v.doc.description)
          .fontSize(12.5).lineHeight(17)
          .fontColor(this.colors().text3)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.pressedId === v.doc.id && this.pressGlow
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressedId === v.doc.id && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressedId === v.doc.id && this.pressGlow ? 30 : 16,
      color: this.pressedId === v.doc.id && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressedId === v.doc.id && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressedId === v.doc.id ? 0.975 : 1, y: this.pressedId === v.doc.id ? 0.975 : 1 })
    .margin({ bottom: Ui.gapS })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedId = v.doc.id; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedId = ''; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('OhosDoc', v.doc.id);
    })
  }

  @Builder
  MiniBadge(label: string, fg: string, bg: string) {
    Text(label)
      .fontSize(10).fontColor(fg)
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .backgroundColor(bg)
      .borderRadius(6)
  }
}
