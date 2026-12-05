import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { Command, emptyCommand } from '../model/Command';
import { PldbSummary, emptyPldbSummary } from '../model/Pldb';
import { OhosDoc, emptyOhosDoc } from '../model/Ohos';
import { FastapiPageSummary, emptyFastapiPageSummary } from '../model/Fastapi';
import { SpringPageSummary, emptySpringPageSummary } from '../model/Spring';
import { SearchRepository, SearchHit } from '../data/SearchRepository';
import { UserStore } from '../data/UserStore';
import { CommandCard } from './CommandCard';
import { PldbCard } from './PldbCard';
import { OhosCard } from './OhosCard';
import { OhosApiCard, OhosApiHit, emptyOhosApiHit } from './OhosApiCard';
import { FastapiCard } from './FastapiCard';
import { SpringCard } from './SpringCard';
import { HiText } from './HiText';
import { Logger } from '../common/Logger';
import { buildSnippet } from '../common/Highlight';
import { highlightTerms } from '../common/Tokenizer';
import { SOURCE_REGISTRY, SourceMeta } from '../common/SourceRegistry';

/**
 * 全页聚合搜索页（NavDestination 'Search'）。
 *
 * v2 检索栈：bigram 中文子串 + 拼音 + bm25 加权 + AND→OR 降级（SearchRepository）。
 * - 结果按 SourceRegistry 动态分组：新数据源上线后自动出现新分组，
 *   未适配专属卡片的源走通用 DocCard 占位；
 * - 命中词条高亮（HiText），摘要无命中时从正文提取命中上下文 snippet；
 * - 搜索历史存于 user.db。
 */
@Component
export struct SearchPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：结果列表滚到底预留，最后一项完整露出可点
  @StorageProp('safeBottom') safeBottom: number = 28;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State keyword: string = '';
  @State allHits: SearchHit[] = [];
  @State history: string[] = [];
  @State searching: boolean = false;
  // 结果类别筛选：'all' 或 SOURCE_REGISTRY 中的 source
  @State activeSource: string = 'all';

  private searchTimer: number = -1;
  private requestSeq: number = 0;
  private scroller: Scroller = new Scroller();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  aboutToAppear(): void {
    this.loadHistory();
  }

  private onLangChanged(): void {
    if (this.keyword.trim() !== '') {
      this.runSearch();
    }
  }

  private async loadHistory(): Promise<void> {
    try {
      this.history = await UserStore.instance.listHistory(12);
    } catch (err) {
      this.history = [];
    }
  }

  private scheduleSearch(): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => {
      this.runSearch();
    }, 250);
  }

  private getTerms(): string[] {
    return highlightTerms(this.keyword.trim());
  }

  private async runSearch(): Promise<void> {
    const kw: string = this.keyword.trim();
    const seq: number = ++this.requestSeq;
    if (kw === '') {
      this.allHits = [];
      this.searching = false;
      this.activeSource = 'all';
      return;
    }
    this.searching = true;
    const t0: number = Date.now();
    try {
      const hits: SearchHit[] = await SearchRepository.instance.search(kw, this.lang, 100);
      if (seq !== this.requestSeq) {
        return; // 过期响应：用户已继续输入，丢弃
      }
      this.allHits = hits;
      this.searching = false;
      Logger.info('Search',
        `搜索「${kw}」命中 ${hits.length} 条，耗时 ${Date.now() - t0}ms`,
        `Search "${kw}": ${hits.length} hits in ${Date.now() - t0}ms`);
    } catch (err) {
      if (seq === this.requestSeq) {
        this.allHits = [];
        this.searching = false;
        Logger.error('Search',
          `搜索「${kw}」失败`,
          `Search "${kw}" failed`);
      }
      return;
    }
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  // 轻量命令对象：详情页会按 id 回查全量数据；摘要替换为含命中的 snippet
  private hitToCommand(hit: SearchHit): Command {
    const cmd: Command = emptyCommand();
    cmd.id = hit.docId;
    cmd.name = hit.title;
    cmd.tagline = buildSnippet(hit.summary, hit.content, this.getTerms());
    cmd.category = hit.group1;
    cmd.hasChinese = hit.hasChinese;
    return cmd;
  }

  private hitToPldb(hit: SearchHit): PldbSummary {
    const s: PldbSummary = emptyPldbSummary();
    s.id = hit.docId;
    s.name = hit.title;
    s.summary = buildSnippet(hit.summary, hit.content, this.getTerms());
    s.primaryTag = hit.group1;
    return s;
  }

  // OpenHarmony 文档轻量对象：详情页按 id 回查全量数据；摘要替换为含命中的 snippet
  private hitToOhos(hit: SearchHit): OhosDoc {
    const d: OhosDoc = emptyOhosDoc();
    d.id = hit.docId;
    d.title = hit.title;
    d.description = buildSnippet(hit.summary, hit.content, this.getTerms());
    d.kitDisplay = hit.group1;
    return d;
  }

  // OpenHarmony 接口方法轻量对象：docId 形如 "docId#方法名"（构建端约定），
  // 卡片点击跳 'OhosDoc' 携带完整串，文档页拆分后过滤定位目标方法
  private hitToOhosApi(hit: SearchHit): OhosApiHit {
    const api: OhosApiHit = emptyOhosApiHit();
    api.routeParam = hit.docId;
    api.fullName = hit.title;
    api.description = buildSnippet(hit.summary, hit.content, this.getTerms());
    api.kitDisplay = hit.group1;
    api.docTitle = hit.group2;
    return api;
  }

  // FastAPI 文档轻量对象：详情页按 id 回查全量数据；摘要替换为含命中的 snippet
  private hitToFastapi(hit: SearchHit): FastapiPageSummary {
    const p: FastapiPageSummary = emptyFastapiPageSummary();
    p.id = hit.docId;
    p.title = hit.title;
    p.description = buildSnippet(hit.summary, hit.content, this.getTerms());
    p.section = hit.group1;
    return p;
  }

  // Spring Boot 文档轻量对象：详情页按 id 回查全量数据；摘要替换为含命中的 snippet
  private hitToSpring(hit: SearchHit): SpringPageSummary {
    const p: SpringPageSummary = emptySpringPageSummary();
    p.id = hit.docId;
    p.title = hit.title;
    p.description = buildSnippet(hit.summary, hit.content, this.getTerms());
    p.section = hit.group1;
    return p;
  }

  private async submitSearch(value: string): Promise<void> {
    const kw: string = value.trim();
    if (kw === '') {
      return;
    }
    clearTimeout(this.searchTimer);
    await this.runSearch();
    try {
      await UserStore.instance.addHistory(kw);
      await this.loadHistory();
    } catch (err) {
      // 历史保存失败不影响搜索
    }
  }

  private async clearHistory(): Promise<void> {
    try {
      await UserStore.instance.clearHistory();
      this.history = [];
      Logger.info('Search', '清除搜索历史', 'Search history cleared');
    } catch (err) {
      // 忽略
    }
  }

  private useHistory(kw: string): void {
    Haptic.tap();
    this.keyword = kw;
    this.runSearch();
  }

  private hitsOf(source: string): SearchHit[] {
    return this.allHits.filter((hit: SearchHit): boolean => hit.source === source);
  }

  private hasResults(): boolean {
    return this.allHits.length > 0;
  }

  // 当前筛选下的命中数（筛选到空类别时结果区给提示，避免空白）
  private filteredCount(): number {
    return this.activeSource === 'all' ? this.allHits.length : this.hitsOf(this.activeSource).length;
  }

  build() {
    NavDestination() {
      Column() {
        // 顶部搜索栏：返回 + 输入框，进入页面自动聚焦
        Row({ space: 10 }) {
          Stack() {
            Text('‹')
              .fontSize(28)
              .fontColor(this.colors().text1)
          }
          .width(38).height(38).borderRadius(10)
          .onClick(() => {
            Haptic.tap();
            this.pathStack.pop();
          })

          Search({
            value: this.keyword,
            placeholder: this.t('搜索命令、百科、API、文档…', 'Search commands, APIs, docs…')
          })
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.colors().surface)
            .borderRadius(23)
            .placeholderColor(this.colors().text3)
            .fontColor(this.colors().text1)
            .defaultFocus(true)
            .onChange((v: string) => {
              this.keyword = v;
              this.scheduleSearch();
            })
            .onSubmit((v: string) => {
              this.submitSearch(v);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.topInset + 10, bottom: 8 })

        if (this.keyword.trim() === '') {
          this.IdleContent()
        } else {
          if (this.hasResults()) {
            this.FilterChips()
          }
          this.ResultContent()
        }
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
  }

  // 空关键词：搜索历史 / 空提示
  @Builder
  IdleContent() {
    if (this.history.length > 0) {
      Column({ space: 8 }) {
        Row() {
          Text(this.t('搜索历史', 'Search history'))
            .fontSize(12).fontColor(this.colors().text3)
          Blank()
          Text(this.t('清除', 'Clear'))
            .fontSize(12).fontColor(this.colors().text3)
            .onClick(() => {
              this.clearHistory();
            })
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
              .onClick(() => {
                this.useHistory(kw);
              })
          }, (kw: string) => kw)
        }.width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 12 })
    } else {
      Column({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(34).fontColor([this.colors().text3])
        Text(this.t('输入关键词，同时搜索 Linux 命令、百科、OpenHarmony API 与 FastAPI、Spring Boot 文档',
          'Type to search commands, encyclopedia, OpenHarmony APIs, FastAPI and Spring Boot docs'))
          .fontSize(13).fontColor(this.colors().text3)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .padding({ left: 40, right: 40 })
    }
  }

  // 有关键词：按 SourceRegistry 动态分组渲染结果（activeSource 筛选后）
  @Builder
  ResultContent() {
    if (this.searching && !this.hasResults()) {
      Column({ space: 12 }) {
        LoadingProgress().width(40).height(40).color(this.colors().accent)
      }
      .width('100%').layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (!this.hasResults()) {
      Column({ space: 10 }) {
        Text(this.t('没有找到相关内容', 'No results found'))
          .fontSize(14).fontColor(this.colors().text3)
          .textAlign(TextAlign.Center)
      }
      .width('100%').layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.filteredCount() === 0) {
      Column({ space: 10 }) {
        Text(this.t('该类别下没有结果', 'No results in this category'))
          .fontSize(14).fontColor(this.colors().text3)
          .textAlign(TextAlign.Center)
      }
      .width('100%').layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Scroll(this.scroller) {
        Column() {
          ForEach(SOURCE_REGISTRY, (meta: SourceMeta) => {
            if ((this.activeSource === 'all' || this.activeSource === meta.source)
              && this.hitsOf(meta.source).length > 0) {
              this.SectionHeader(
                this.lang === Lang.ZH ? meta.labelZh : meta.labelEn,
                this.hitsOf(meta.source).length)
              ForEach(this.hitsOf(meta.source), (hit: SearchHit) => {
                if (meta.source === 'cmd') {
                  CommandCard({ cmd: this.hitToCommand(hit), highlight: this.getTerms() })
                } else if (meta.source === 'pldb') {
                  PldbCard({ item: this.hitToPldb(hit), highlight: this.getTerms() })
                } else if (meta.source === 'ohos') {
                  OhosCard({ doc: this.hitToOhos(hit), highlight: this.getTerms() })
                } else if (meta.source === 'ohos_api') {
                  OhosApiCard({ api: this.hitToOhosApi(hit), highlight: this.getTerms() })
                } else if (meta.source === 'fastapi') {
                  FastapiCard({ page: this.hitToFastapi(hit), highlight: this.getTerms() })
                } else if (meta.source === 'spring') {
                  SpringCard({ page: this.hitToSpring(hit), highlight: this.getTerms() })
                } else {
                  this.DocCard(hit)
                }
              }, (hit: SearchHit) => `${hit.source}_${hit.docId}_${this.keyword}`)
            }
          }, (meta: SourceMeta) => `${meta.source}_${this.activeSource}`)

          Row().width('100%').height(this.safeBottom + 12)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
  }

  // 结果类别筛选条：全部 / 各数据源（含计数），选中只展示该类别
  @Builder
  FilterChips() {
    Scroll() {
      Row({ space: 8 }) {
        this.SourceChip('all', this.t('全部', 'All'), this.allHits.length)
        ForEach(SOURCE_REGISTRY, (meta: SourceMeta) => {
          this.SourceChip(meta.source,
            this.lang === Lang.ZH ? meta.labelZh : meta.labelEn,
            this.hitsOf(meta.source).length)
        }, (meta: SourceMeta) => `${meta.source}_${this.hitsOf(meta.source).length}_${this.activeSource}`)
      }
      .padding({ left: 16, right: 16 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Start)
    .width('100%')
    .margin({ bottom: 2 })
  }

  @Builder
  SourceChip(source: string, label: string, count: number) {
    Row({ space: 5 }) {
      Text(label)
        .fontSize(13)
        .fontColor(this.activeSource === source ? '#FFFFFF' : this.colors().text2)
        .maxLines(1)
      Text(`${count}`)
        .fontSize(11.5)
        .fontColor(this.activeSource === source
          ? Ui.a('#FFFFFF', 0.85) : this.colors().text3)
        .fontFamily('monospace')
    }
    .padding({ left: 13, right: 13, top: 7, bottom: 7 })
    .borderRadius(999)
    .backgroundColor(this.activeSource === source
      ? this.colors().accent : this.colors().surface)
    .border({ width: 1, color: this.activeSource === source
      ? this.colors().accent : this.colors().border })
    .onClick(() => {
      if (this.activeSource !== source) {
        Haptic.tap();
        this.activeSource = source;
        this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
      }
    })
  }

  // 通用文档卡片：新数据源未适配专属卡片时的占位渲染（含高亮）
  @Builder
  DocCard(hit: SearchHit) {
    Column({ space: 10 }) {
      HiText({
        text: hit.title,
        terms: this.getTerms(),
        fontSize: 17,
        color: this.colors().text1,
        accent: this.colors().accent,
        weight: FontWeight.Bold,
        maxLines: 2,
        lineH: 23
      }).width('100%')

      HiText({
        text: buildSnippet(hit.summary, hit.content, this.getTerms()),
        terms: this.getTerms(),
        fontSize: 13.5,
        color: this.colors().text2,
        accent: this.colors().accent,
        maxLines: 3,
        lineH: 19
      }).width('100%')

      if (hit.group1 !== '') {
        Row({ space: 6 }) {
          Row()
            .width(7).height(7).borderRadius(3.5)
            .backgroundColor(this.colors().accent)
          Text(hit.group1)
            .fontSize(12.5).fontColor(this.colors().text2)
            .maxLines(1)
        }
      }
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({ width: 1, color: this.colors().border })
    .margin({ bottom: 12 })
  }

  @Builder
  SectionHeader(label: string, count: number) {
    Row({ space: 8 }) {
      Row()
        .width(4).height(14).borderRadius(2)
        .backgroundColor(this.colors().accent)
      Text(label)
        .fontSize(14).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
      Text(`${count}`)
        .fontSize(12).fontColor(this.colors().text3)
        .fontFamily('monospace')
      Blank()
    }
    .width('100%')
    .padding({ top: 14, bottom: 10 })
  }
}
