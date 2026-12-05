import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { FastapiBlock, FastapiBody, emptyFastapiBody } from '../model/Fastapi';
import { SpringPageSummary, emptySpringPageSummary } from '../model/Spring';
import { SpringRepository } from '../data/SpringRepository';
import { FaBlockItem } from './FastapiDocPage';
import { UserStore, FavKind } from '../data/UserStore';
import { pasteboard } from '@kit.BasicServicesKit';

// 目录跳转条目：正文块下标 + 标题
interface SpTocEntry {
  idx: number;
  title: string;
  level: number;
}

// 应用属性页 id（正文 19 个大表已拆入 spring_property，页内大表不直接渲染）
const SPRING_PROP_PAGE_ID = 'appendix/application-properties/index';

/**
 * Spring Boot 文档详情（NavDestination 'SpringDoc'，参数 = 文档页 id）。
 *
 * 与 FastapiDocPage 的关键差异：中英文是两份独立数据（zh 4.1.1 / en 4.2.0），
 * 双查两库实现语言模式条：中文 / 英文 / 对照（上下排列，对照模式隐藏目录条）。
 * - 仅英文页（zh 库缺失）：显示「暂无中文版本」横幅 + 英文原文；
 * - has_error 页（Javadoc 兜底）：顶部弱化提示 + 原始链接复制；
 * - 应用属性页（id = appendix/application-properties/index）：页内 >30 行的
 *   大表不渲染，替换为「应用属性速查」入口卡跳转 'SpringProps'；
 * - 行内链接解析 docs.spring.io / docs.springframework.org.cn 的
 *   /spring-boot/ 前缀（剥 #锚点、.html 后缀，跳过版本段）得文档 id。
 */
@Component
export struct SpringDocPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State loaded: boolean = false;
  @State notFound: boolean = false;
  @State zhPage: SpringPageSummary = emptySpringPageSummary();
  @State enPage: SpringPageSummary = emptySpringPageSummary();
  @State zhAvail: boolean = false;
  @State enAvail: boolean = false;
  @State zhBody: FastapiBody = emptyFastapiBody();
  @State enBody: FastapiBody = emptyFastapiBody();
  @State zhBodyLoaded: boolean = false;
  @State enBodyLoaded: boolean = false;
  @State viewMode: string = 'zh';      // zh / en / both
  @State toc: SpTocEntry[] = [];
  @State zhVersion: string = '';
  @State enVersion: string = '';
  @State isFav: boolean = false;
  // 详情页收藏变更后自增，驱动收藏页刷新
  @Consume('favVersion') favVersion: number = 0;

  private targetId: string = '';
  private detailScroller: Scroller = new Scroller();
  // h1/h2 标题锚点：块下标 → 内容列内布局 Y（onAreaChange 记录，滚动不变）
  private headingY: Map<number, number> = new Map<number, number>();

  private colors() {
    return Ui.colors(this.isDark);
  }

  private t(zh: string, en: string): string {
    return Ui.t(this.lang, zh, en);
  }

  private onLangChanged(): void {
    if (this.targetId !== '') {
      this.loadDetail();
    }
  }

  private async loadFavState(): Promise<void> {
    if (this.targetId === '') {
      return;
    }
    this.isFav = await UserStore.instance.isFavorite(FavKind.SPRING, this.targetId);
  }

  // 先落库再改 UI，失败时按钮状态保持不变
  private async toggleFav(): Promise<void> {
    if (this.targetId === '') {
      return;
    }
    Haptic.tap();
    const target = !this.isFav;
    try {
      if (target) {
        await UserStore.instance.addFavorite(FavKind.SPRING, this.targetId);
      } else {
        await UserStore.instance.removeFavorite(FavKind.SPRING, this.targetId);
      }
      this.isFav = target;
      this.favVersion += 1;
    } catch (err) {
      console.error('收藏操作失败');
    }
  }

  private async loadDetail(): Promise<void> {
    if (this.targetId === '') {
      this.notFound = true;
      this.loaded = true;
      return;
    }
    try {
      const zh: SpringPageSummary | null = await SpringRepository.instance.getPage(this.targetId, Lang.ZH);
      const en: SpringPageSummary | null = await SpringRepository.instance.getPage(this.targetId, Lang.EN);
      this.zhPage = zh !== null ? zh : emptySpringPageSummary();
      this.enPage = en !== null ? en : emptySpringPageSummary();
      this.zhAvail = zh !== null;
      this.enAvail = en !== null;
      this.zhBodyLoaded = false;
      this.enBodyLoaded = false;
      this.zhBody = emptyFastapiBody();
      this.enBody = emptyFastapiBody();
      if (!this.zhAvail && !this.enAvail) {
        this.notFound = true;
        this.toc = [];
      } else {
        this.notFound = false;
        // 默认视图：界面语言优先，缺失时落到另一语言
        if (this.lang === Lang.ZH) {
          this.viewMode = this.zhAvail ? 'zh' : 'en';
        } else {
          this.viewMode = this.enAvail ? 'en' : 'zh';
        }
        // 双语版本号（脚注展示）
        if (this.zhAvail) {
          this.zhVersion = await SpringRepository.instance.versionNote(Lang.ZH);
        }
        if (this.enAvail) {
          this.enVersion = await SpringRepository.instance.versionNote(Lang.EN);
        }
        await this.ensureBody(this.viewMode);
        this.toc = this.buildToc(this.activeBody());
      }
    } catch (err) {
      this.notFound = true;
    }
    this.headingY.clear();
    this.loaded = true;
  }

  // 按需加载对应语言正文（切换视图时懒查，已加载不重复查询）
  private async ensureBody(mode: string): Promise<void> {
    if (mode === 'en' || mode === 'both') {
      if (!this.enBodyLoaded) {
        const body: FastapiBody | null =
          await SpringRepository.instance.getBody(this.targetId, Lang.EN);
        this.enBody = body !== null ? body : emptyFastapiBody();
        this.enBodyLoaded = true;
      }
    }
    if (mode === 'zh' || mode === 'both') {
      if (!this.zhBodyLoaded) {
        const body: FastapiBody | null =
          await SpringRepository.instance.getBody(this.targetId, Lang.ZH);
        this.zhBody = body !== null ? body : emptyFastapiBody();
        this.zhBodyLoaded = true;
      }
    }
  }

  // 当前视图正文（both 模式取中文做目录/标题基准）
  private activeBody(): FastapiBody {
    if (this.viewMode === 'en') {
      return this.enBody;
    }
    return this.zhBody;
  }

  private activePage(): SpringPageSummary {
    if (this.viewMode === 'en') {
      return this.enPage;
    }
    return this.zhPage;
  }

  private activeVersion(): string {
    if (this.viewMode === 'en') {
      return this.enVersion;
    }
    return this.zhVersion;
  }

  // 目录条目：正文中 level ≤ 2 的标题块
  private buildToc(body: FastapiBody): SpTocEntry[] {
    const toc: SpTocEntry[] = [];
    for (let i: number = 0; i < body.blocks.length; i++) {
      const blk: FastapiBlock = body.blocks[i];
      if (blk.t === 'h' && blk.level <= 2 && blk.text !== '') {
        toc.push({ idx: i, title: blk.text, level: blk.level });
      }
    }
    return toc;
  }

  private recordAnchor(idx: number, y: number): void {
    this.headingY.set(idx, y);
  }

  private jumpTo(idx: number): void {
    Haptic.tap();
    const y: number | undefined = this.headingY.get(idx);
    const target: number = y === undefined ? 0 : y;
    this.detailScroller.scrollTo({
      xOffset: 0,
      yOffset: Math.max(0, target - 8),
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  // 站内链接解析：剥 docs.spring.io / docs.springframework.org.cn 域名 + /spring-boot/
  // 前缀 + 版本段（如 4.2.0）+ #锚点 + .html 后缀 + 尾斜杠 → 文档 id
  private pageIdFromHref(href: string): string {
    let rest: string = '';
    if (href.startsWith('https://docs.spring.io/spring-boot/')) {
      rest = href.substring('https://docs.spring.io/spring-boot/'.length);
    } else if (href.startsWith('https://docs.springframework.org.cn/spring-boot/')) {
      rest = href.substring('https://docs.springframework.org.cn/spring-boot/'.length);
    } else {
      return '';
    }
    const hashIdx: number = rest.indexOf('#');
    if (hashIdx >= 0) {
      rest = rest.substring(0, hashIdx);
    }
    if (rest.endsWith('/')) {
      rest = rest.substring(0, rest.length - 1);
    }
    if (rest.endsWith('.html')) {
      rest = rest.substring(0, rest.length - 5);
    }
    // 跳过版本段（如 4.2.0 / 4.1.1-SNAPSHOT）：首位为数字且含点
    const slashIdx: number = rest.indexOf('/');
    if (slashIdx > 0) {
      const head: string = rest.substring(0, slashIdx);
      if (head.length > 0 && head[0] >= '0' && head[0] <= '9' && head.indexOf('.') >= 0) {
        rest = rest.substring(slashIdx + 1);
      }
    }
    return rest;
  }

  // 行内链接点击：站内文档压栈跳转；站外 / 未知 id / 当前页 → toast（应用无网络权限）
  private async resolveLink(href: string): Promise<void> {
    Haptic.tap();
    const id: string = this.pageIdFromHref(href);
    if (id === '' || id === this.targetId) {
      this.toast(`${this.t('外部链接：', 'External link: ')}${href}`);
      return;
    }
    try {
      const exists: boolean = await SpringRepository.instance.existsAny(id);
      if (!exists) {
        this.toast(`${this.t('外部链接：', 'External link: ')}${href}`);
        return;
      }
      this.pathStack.pushPathByName('SpringDoc', id);
    } catch (err) {
      this.toast(`${this.t('外部链接：', 'External link: ')}${href}`);
    }
  }

  // 应用属性页判定：页内大表已拆库，正文不直接渲染
  private isPropPage(): boolean {
    return this.targetId === SPRING_PROP_PAGE_ID;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private async copyText(text: string): Promise<void> {
    Haptic.tap();
    if (text === '') {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast(this.t('已复制', 'Copied'));
    } catch (err) {
      this.toast(text);
    }
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()
        if (this.loaded && !this.notFound && this.viewMode !== 'both' && this.toc.length > 0) {
          this.TocBar()
        }
        Scroll(this.detailScroller) {
          Column() {
            if (!this.loaded) {
              Column({ space: 14 }) {
                LoadingProgress().width(44).height(44).color(this.colors().accent)
                Text(this.t('正在加载…', 'Loading…'))
                  .fontSize(14).fontColor(this.colors().text2)
              }
              .width('100%')
              .padding({ top: 60 })
            } else if (this.notFound) {
              Column({ space: 12 }) {
                Text('?')
                  .fontSize(34).fontColor(this.colors().text3)
                Text(this.t('未找到该文档', 'Document not found'))
                  .fontSize(15).fontColor(this.colors().text2)
              }
              .width('100%')
              .padding({ top: 60 })
            } else {
              this.TitleBlock()

              // 仅英文页（zh 界面语言）：横幅说明后展示英文原文
              if (this.lang === Lang.ZH && this.viewMode === 'en' && !this.zhAvail) {
                this.EnOnlyBanner()
              }

              // has_error 页（Javadoc 兜底）：弱化提示 + 原始链接复制
              if (this.activePage().hasError) {
                this.ErrorHint()
              }

              // 应用属性页：大表入口卡（页内 >30 行表格不渲染）
              if (this.isPropPage()) {
                this.PropsEntryCard()
              }

              if (this.viewMode === 'both') {
                this.BodyBlocks('zh')
                this.BothDivider()
                this.BodyBlocks('en')
              } else {
                this.BodyBlocks(this.viewMode)
              }

              Column({ space: 4 }) {
                Text(this.t('数据来源：Spring Boot 官方文档', 'Source: Spring Boot docs'))
                  .fontSize(12.5).fontColor(this.colors().text3)
                Row({ space: 6 }) {
                  if (this.activeVersion() !== '') {
                    Text(`v${this.activeVersion()}`)
                      .fontSize(11.5).fontColor(this.colors().text3)
                      .fontFamily('monospace')
                  }
                  Text(this.targetId)
                    .fontSize(11.5).fontColor(this.colors().text3).fontFamily('monospace')
                }
              }
              .alignItems(HorizontalAlign.Start).width('100%')
              .margin({ top: 24, bottom: this.safeBottom + 16 })
            }
          }
          .width('100%')
          .padding({ left: Ui.padPage, right: Ui.padPage, top: 10 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .backgroundColor(this.colors().bg)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Top)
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
        this.targetId = p;
      }
      this.loadDetail();
      this.loadFavState();
      // 最近浏览埋点：每次进入页面记录一次（语言/视图切换不重复记录）
      UserStore.instance.recordView(FavKind.SPRING, this.targetId).catch(() => {});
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

      Text(this.activePage().title !== '' ? this.activePage().title : this.targetId)
        .fontSize(15.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent)
        .layoutWeight(1).textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Stack() {
        Text(this.isFav ? '♥' : '♡')
          .fontSize(22)
          .fontColor(this.isFav ? '#F87171' : this.colors().text2)
      }
      .width(38).height(38).borderRadius(10)
      .onClick(() => { this.toggleFav(); })
    }
    .width('100%').height(56)
    .padding({ left: 8, right: 8 })
  }

  // 语言模式条：中文 / 英文 / 对照（两种语言都有时显示）
  @Builder
  ViewModeBar() {
    Row({ space: 0 }) {
      Row({ space: 6 }) {
        Text(this.t('中文', 'Chinese'))
          .fontSize(12.5)
          .fontColor(this.viewMode === 'zh' ? '#FFFFFF' : this.colors().text2)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(this.viewMode === 'zh' ? this.colors().accent : this.colors().surface)
      .borderRadius({ topLeft: 999, bottomLeft: 999 })
      .onClick(() => { this.switchView('zh'); })

      Row({ space: 6 }) {
        Text(this.t('英文', 'English'))
          .fontSize(12.5)
          .fontColor(this.viewMode === 'en' ? '#FFFFFF' : this.colors().text2)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(this.viewMode === 'en' ? this.colors().accent : this.colors().surface)
      .onClick(() => { this.switchView('en'); })

      Row({ space: 6 }) {
        Text(this.t('对照', 'Both'))
          .fontSize(12.5)
          .fontColor(this.viewMode === 'both' ? '#FFFFFF' : this.colors().text2)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(this.viewMode === 'both' ? this.colors().accent : this.colors().surface)
      .borderRadius({ topRight: 999, bottomRight: 999 })
      .onClick(() => { this.switchView('both'); })
    }
    .borderRadius(999)
    .border({ width: 1, color: this.colors().border })
    .clip(true)
    .margin({ top: 4, bottom: 8 })
  }

  // 目录跳转条：h1/h2 锚点 chips，点按平滑滚动到对应标题
  @Builder
  TocBar() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.toc, (entry: SpTocEntry) => {
          Text(entry.title)
            .fontSize(12.5)
            .fontColor(this.colors().text2)
            .maxLines(1)
            .constraintSize({ maxWidth: 180 })
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .onClick(() => {
              this.jumpTo(entry.idx);
            })
        }, (entry: SpTocEntry) => `${entry.idx}_${entry.title}_${this.lang}`)
      }
      .padding({ left: Ui.padPage, right: Ui.padPage })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Start)
    .width('100%')
    .margin({ bottom: 6 })
  }

  @Builder
  TitleBlock() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.activePage().title)
          .fontSize(23).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        // 双语都在：顶栏放语言模式条会太挤，放标题右侧
        if (this.zhAvail && this.enAvail) {
          this.ViewModeBar()
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Flex({ wrap: FlexWrap.Wrap }) {
        Text('Spring Boot')
          .fontSize(11).fontColor(this.colors().text3)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(6)
          .margin({ right: 8, bottom: 8 })
        if (this.activePage().section !== '') {
          Text(this.activePage().section)
            .fontSize(11).fontColor(this.colors().accent)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              Haptic.tap();
              // 回跳首页 Spring Boot 板块并预选该分区（section_key 归一）
              AppStorage.setOrCreate('spPickSection', this.activePage().sectionKey);
              AppStorage.setOrCreate('spPickTick', Date.now());
              AppStorage.setOrCreate('homeSection', 5);
              this.pathStack.pop();
            })
        }
        if (this.viewMode === 'en' && !this.zhAvail) {
          Text(this.t('仅英文', 'EN only'))
            .fontSize(11).fontColor(this.colors().amber)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().amberBg)
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
        }
      }
      .width('100%')

      if (this.activePage().pathTitles.length > 1) {
        Text(this.activePage().pathTitles.join(' / '))
          .fontSize(12).fontColor(this.colors().text3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.activePage().description !== '') {
        Text(this.activePage().description)
          .fontSize(14).lineHeight(21)
          .fontColor(this.colors().text2)
          .width('100%')
      }
    }
    .width('100%')
    .margin({ top: 12 })
  }

  // 仅英文内容横幅：中文界面下说明「暂无中文版本，以下为英文原文」
  @Builder
  EnOnlyBanner() {
    Row({ space: 8 }) {
      Text('⚠')
        .fontSize(14).fontColor(this.colors().amber)
      Text(this.t('此内容暂无中文版本，以下为英文原文。',
        'No Chinese version for this page; showing the English original.'))
        .fontSize(12.5).lineHeight(18)
        .fontColor(this.colors().amber)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.colors().amberBg)
    .borderRadius(Ui.rBlock)
    .border({ width: { left: 3 }, color: this.colors().amber })
    .margin({ top: 8, bottom: 4 })
  }

  // Javadoc 兜底页提示：原始页面抓取失败，附原始链接复制
  @Builder
  ErrorHint() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('⚠')
          .fontSize(13).fontColor(this.colors().amber)
        Text(this.t('原始 Javadoc 页面', 'Raw Javadoc page'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().amber)
          .layoutWeight(1)
      }
      .width('100%')

      Text(this.t('本页为原始 Javadoc 兜底内容，可读性有限。', 'This is a raw Javadoc fallback with limited readability.'))
        .fontSize(12).lineHeight(17)
        .fontColor(this.colors().text3)

      if (this.activePage().url !== '') {
        Row({ space: 8 }) {
          Text(this.activePage().url)
            .fontSize(11).fontColor(this.colors().text3)
            .fontFamily('monospace')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.t('复制', 'Copy'))
            .fontSize(11.5).fontColor(this.colors().accent)
            .onClick(() => { this.copyText(this.activePage().url); })
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.colors().amberBg)
    .borderRadius(Ui.rBlock)
    .border({ width: { left: 3 }, color: this.colors().amber })
    .margin({ top: 8, bottom: 4 })
  }

  // 应用属性页大表入口卡：跳转属性速查页（spring_property 拆库检索）
  @Builder
  PropsEntryCard() {
    Row({ space: 10 }) {
      Stack() {
        Text('{}')
          .fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent)
          .fontFamily('monospace')
      }
      .width(34).height(34).borderRadius(Ui.rBlock)
      .backgroundColor(this.colors().accentSoft)

      Column({ space: 3 }) {
        Text(this.t('应用属性速查', 'Application Properties'))
          .fontSize(13.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
        Text(this.t('本页含数千行属性表格，已拆分为速查数据库，点击按名称检索',
          'Thousands of property rows extracted; tap to search by name'))
          .fontSize(11.5).lineHeight(16)
          .fontColor(this.colors().text3)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('›')
        .fontSize(17).fontColor(this.colors().text3)
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.colors().accentSoft)
    .borderRadius(Ui.rBlock)
    .border({ width: 1, color: Ui.a(this.colors().accent, 0.35) })
    .margin({ top: 8, bottom: 8 })
    .onClick(() => {
      Haptic.tap();
      this.pathStack.pushPathByName('SpringProps', '');
    })
  }

  // 对照模式分隔：中文正文在上、英文原文在下
  @Builder
  BothDivider() {
    Row({ space: 10 }) {
      Row()
        .layoutWeight(1).height(1)
        .backgroundColor(this.colors().border)
      Text(this.t('English 原文', 'English original'))
        .fontSize(11.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text3)
      Row()
        .layoutWeight(1).height(1)
        .backgroundColor(this.colors().border)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: 22, bottom: 10 })
  }

  // 正文块序列：应用属性页跳过 >30 行大表（入口卡替代），其余 FaBlockItem 渲染
  @Builder
  BodyBlocks(mode: string) {
    if (mode === 'en') {
      ForEach(this.enBody.blocks, (blk: FastapiBlock, idx: number) => {
        if (!this.isPropPage() || blk.t !== 'table' || blk.rows.length <= 30) {
          FaBlockItem({
            block: blk,
            blockIdx: this.viewMode === 'both' ? -1 : idx,
            onAnchor: (i: number, y: number): void => { this.recordAnchor(i, y); },
            onLink: (href: string): void => { this.resolveLink(href); }
          })
        }
      }, (blk: FastapiBlock, idx: number) => `en_${idx}_${blk.t}_${this.lang}`)
    } else {
      ForEach(this.zhBody.blocks, (blk: FastapiBlock, idx: number) => {
        if (!this.isPropPage() || blk.t !== 'table' || blk.rows.length <= 30) {
          FaBlockItem({
            block: blk,
            blockIdx: this.viewMode === 'both' ? -1 : idx,
            onAnchor: (i: number, y: number): void => { this.recordAnchor(i, y); },
            onLink: (href: string): void => { this.resolveLink(href); }
          })
        }
      }, (blk: FastapiBlock, idx: number) => `zh_${idx}_${blk.t}_${this.lang}`)
    }
  }

  // 语言模式切换：懒加载正文 + 重建目录锚点 + 回顶
  private async switchView(mode: string): Promise<void> {
    if (mode === this.viewMode) {
      return;
    }
    this.viewMode = mode;
    this.headingY.clear();
    await this.ensureBody(mode);
    this.toc = this.buildToc(this.activeBody());
    this.detailScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 220, curve: Curve.Friction } });
  }
}
