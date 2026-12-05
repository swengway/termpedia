import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import {
  FastapiPageSummary, FastapiBody, FastapiBlock, FastapiSeg,
  emptyFastapiPageSummary, emptyFastapiBody, emptyFastapiBlock
} from '../model/Fastapi';
import { FastapiRepository } from '../data/FastapiRepository';
import { FaSegText } from './FaSegText';
import { UserStore, FavKind } from '../data/UserStore';
import { pasteboard } from '@kit.BasicServicesKit';

// 目录跳转条目：正文块下标 + 标题
interface FaTocEntry {
  idx: number;
  title: string;
  level: number;
}

// 提示卡配色（kind: tip/note/warning/danger，主题无绿/红 token，按源站点色硬编码）
interface FaNotePalette {
  fg: string;
  bg: string;
}

/**
 * FastAPI 文档详情（NavDestination 'FastapiDoc'，参数 = 文档页 id）。
 *
 * 渲染层次：标题徽标区（分区徽标可回跳分区列表）→ 目录跳转条（h1/h2 锚点，
 * onAreaChange 记录布局位）→ 正文块渲染（h/p/code/note/det/list/table/q/hr 九类，
 * 见 FaBlockItem）→ 数据来源脚注。
 * 行内链接：FaSegText 属性字符串方案，点击回调 resolveLink —— 站内链接剥
 * fastapi.tiangolo.com 前缀与语言段解析出文档 id，存在则压栈 'FastapiDoc'，
 * 否则 toast 提示为外部链接（应用无网络权限，不跳浏览器）。
 */
@Component
export struct FastapiDocPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State loaded: boolean = false;
  @State notFound: boolean = false;
  @State page: FastapiPageSummary = emptyFastapiPageSummary();
  @State body: FastapiBody = emptyFastapiBody();
  @State toc: FaTocEntry[] = [];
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
    this.isFav = await UserStore.instance.isFavorite(FavKind.FASTAPI, this.targetId);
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
        await UserStore.instance.addFavorite(FavKind.FASTAPI, this.targetId);
      } else {
        await UserStore.instance.removeFavorite(FavKind.FASTAPI, this.targetId);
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
      const page: FastapiPageSummary | null =
        await FastapiRepository.instance.getPage(this.targetId, this.lang);
      if (page === null) {
        this.notFound = true;
        this.page = emptyFastapiPageSummary();
        this.body = emptyFastapiBody();
        this.toc = [];
      } else {
        this.page = page;
        this.notFound = false;
        const body: FastapiBody | null =
          await FastapiRepository.instance.getBody(this.targetId, this.lang);
        this.body = body !== null ? body : emptyFastapiBody();
        this.toc = this.buildToc(this.body);
      }
    } catch (err) {
      this.notFound = true;
    }
    this.headingY.clear();
    this.loaded = true;
  }

  // 目录条目：正文中 level ≤ 2 的标题块
  private buildToc(body: FastapiBody): FaTocEntry[] {
    const toc: FaTocEntry[] = [];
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

  // 站内链接解析：剥域名 + zh/|en/ 语言段 + #锚点 + 尾斜杠 → 文档 id
  private pageIdFromHref(href: string): string {
    const prefix: string = 'https://fastapi.tiangolo.com/';
    if (!href.startsWith(prefix)) {
      return '';
    }
    let h: string = href.substring(prefix.length);
    if (h.startsWith('zh/')) {
      h = h.substring(3);
    } else if (h.startsWith('en/')) {
      h = h.substring(3);
    }
    const hashIdx: number = h.indexOf('#');
    if (hashIdx >= 0) {
      h = h.substring(0, hashIdx);
    }
    if (h.endsWith('/')) {
      h = h.substring(0, h.length - 1);
    }
    return h;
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
      const page: FastapiPageSummary | null =
        await FastapiRepository.instance.getPage(id, this.lang);
      if (page === null) {
        this.toast(`${this.t('外部链接：', 'External link: ')}${href}`);
        return;
      }
      this.pathStack.pushPathByName('FastapiDoc', id);
    } catch (err) {
      this.toast(`${this.t('外部链接：', 'External link: ')}${href}`);
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()
        if (this.loaded && !this.notFound && this.toc.length > 0) {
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

              ForEach(this.body.blocks, (blk: FastapiBlock, idx: number) => {
                FaBlockItem({
                  block: blk,
                  blockIdx: idx,
                  onAnchor: (i: number, y: number): void => { this.recordAnchor(i, y); },
                  onLink: (href: string): void => { this.resolveLink(href); }
                })
              }, (blk: FastapiBlock, idx: number) => `${idx}_${blk.t}_${this.lang}`)

              Column({ space: 4 }) {
                Text(this.t('数据来源：FastAPI 官方文档', 'Source: FastAPI docs'))
                  .fontSize(12.5).fontColor(this.colors().text3)
                Text(this.page.id)
                  .fontSize(11.5).fontColor(this.colors().text3).fontFamily('monospace')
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
      // 最近浏览埋点：每次进入页面记录一次（语言切换不重复记录）
      UserStore.instance.recordView(FavKind.FASTAPI, this.targetId).catch(() => {});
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

      Text(this.page.title !== '' ? this.page.title : this.targetId)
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

  // 目录跳转条：h1/h2 锚点 chips，点按平滑滚动到对应标题
  @Builder
  TocBar() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.toc, (entry: FaTocEntry) => {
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
        }, (entry: FaTocEntry) => `${entry.idx}_${entry.title}_${this.lang}`)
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
      Text(this.page.title)
        .fontSize(23).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        Text('FastAPI')
          .fontSize(11).fontColor(this.colors().text3)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(6)
          .margin({ right: 8, bottom: 8 })
        if (this.page.section !== '') {
          Text(this.page.section)
            .fontSize(11).fontColor(this.colors().accent)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              Haptic.tap();
              // 回跳首页 FastAPI 板块（单页目录浏览器）并预选该分区
              AppStorage.setOrCreate('faPickSection', this.page.section);
              AppStorage.setOrCreate('faPickTick', Date.now());
              AppStorage.setOrCreate('homeSection', 4);
              this.pathStack.pop();
            })
        }
      }
      .width('100%')

      if (this.page.pathTitles.length > 1) {
        Text(this.page.pathTitles.join(' / '))
          .fontSize(12).fontColor(this.colors().text3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.page.description !== '') {
        Text(this.page.description)
          .fontSize(14).lineHeight(21)
          .fontColor(this.colors().text2)
          .width('100%')
      }
    }
    .width('100%')
    .margin({ top: 12 })
  }
}

/**
 * FastAPI 正文块渲染器（九类块统一分发，note/det 子块递归渲染）。
 * 被 SpringDocPage 复用（Spring 正文与 FastAPI 同构，见 build_db.py fa_transform_block）。
 * - h：标题（level 1~4 分级字号），level ≤ 2 时经 onAnchor 上报布局位供目录跳转；
 * - p/q：FaSegText 富文本段落（q 附 accent 左边线）；
 * - code：mac 圆点终端头 + 语言标签 + 复制 + 横向滚动代码体；
 * - list：有序/无序列表（marker + 富文本项）；
 * - table：逐行卡片式（移动端窄屏不溢出），表头列存在时以「表头: 内容」展示；
 * - note：tip/note/warning/danger/important/caution 多色提示卡（左粗边 + 浅底 + 着色标题）；
 * - det：details/summary 折叠块，默认收起，点标题动画展开；
 * - hr：分隔线。
 */
@Component
export struct FaBlockItem {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  block: FastapiBlock = emptyFastapiBlock();
  blockIdx: number = -1;                 // 正文块下标（note/det 内部子块为 -1，不参与锚点）
  nested: boolean = false;               // note/det 内部：缩小上下间距
  onAnchor: (idx: number, y: number) => void = (idx: number, y: number) => {};
  onLink: (href: string) => void = (href: string) => {};
  @State detOpen: boolean = false;

  private colors() {
    return Ui.colors(this.isDark);
  }

  private t(zh: string, en: string): string {
    return Ui.t(this.lang, zh, en);
  }

  private lenToNum(v: Length | undefined): number {
    return typeof v === 'number' ? v : 0;
  }

  // 标题字号：h1=20 h2=16.5 h3=15 h4+=14
  private headingSize(level: number): number {
    if (level <= 1) {
      return 20;
    }
    if (level === 2) {
      return 16.5;
    }
    if (level === 3) {
      return 15;
    }
    return 14;
  }

  // 提示卡配色：主题无绿/红 token，按站点语义色硬编码（明暗各一档）；
  // Spring 文档复用时额外支持 important（蓝）/caution（amber，与 warning 同色系）
  private notePalette(): FaNotePalette {
    const c = this.colors();
    let fg: string = c.accent;
    if (this.block.kind === 'tip') {
      fg = this.isDark ? '#4ADE80' : '#16A34A';
    } else if (this.block.kind === 'danger') {
      fg = this.isDark ? '#F87171' : '#DC2626';
    } else if (this.block.kind === 'warning' || this.block.kind === 'caution') {
      fg = c.amber;
    } else if (this.block.kind === 'important') {
      fg = this.isDark ? '#60A5FA' : '#2563EB';
    }
    let bg: string;
    if (this.block.kind === 'note' || this.block.kind === 'important') {
      bg = c.accentSoft;
    } else if (this.block.kind === 'warning' || this.block.kind === 'caution') {
      bg = c.amberBg;
    } else {
      bg = Ui.a(fg, this.isDark ? 0.12 : 0.07);
    }
    return { fg: fg, bg: bg };
  }

  private noteTitle(): string {
    if (this.block.title !== '') {
      return this.block.title;
    }
    if (this.block.kind === 'tip') {
      return this.t('提示', 'Tip');
    }
    if (this.block.kind === 'warning') {
      return this.t('警告', 'Warning');
    }
    if (this.block.kind === 'danger') {
      return this.t('危险', 'Danger');
    }
    if (this.block.kind === 'important') {
      return this.t('重要', 'Important');
    }
    if (this.block.kind === 'caution') {
      return this.t('注意', 'Caution');
    }
    return this.t('注', 'Note');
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

  // 子块（note/det 内部）统一构造
  @Builder
  ChildBlock(child: FastapiBlock) {
    FaBlockItem({
      block: child,
      blockIdx: -1,
      nested: true,
      onLink: (href: string): void => { this.onLink(href); }
    })
  }

  build() {
    if (this.block.t === 'h') {
      this.HeadingBlock()
    } else if (this.block.t === 'p') {
      FaSegText({
        segs: this.block.segs,
        textColor: this.colors().text2,
        codeColor: this.colors().accent,
        codeBg: this.colors().accentSoft,
        linkColor: this.colors().accent,
        sizeFp: 13.5,
        lineH: 21,
        onLink: (href: string): void => { this.onLink(href); }
      })
      .width('100%')
      .margin({ top: this.nested ? 0 : 4, bottom: 4 })
    } else if (this.block.t === 'code') {
      this.CodeBlock()
    } else if (this.block.t === 'note') {
      this.NoteBlock()
    } else if (this.block.t === 'det') {
      this.DetBlock()
    } else if (this.block.t === 'list') {
      this.ListBlock()
    } else if (this.block.t === 'table') {
      this.TableBlock()
    } else if (this.block.t === 'q') {
      this.QuoteBlock()
    } else if (this.block.t === 'hr') {
      Divider()
        .color(this.colors().border)
        .width('100%')
        .margin({ top: 12, bottom: 12 })
    }
  }

  @Builder
  HeadingBlock() {
    Column() {
      Text(this.block.text)
        .fontSize(this.headingSize(this.block.level))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .margin({
      top: this.nested ? 10 : (this.block.level <= 2 ? 22 : 16),
      bottom: 6
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      // h1/h2 锚点上报（仅顶层标题块）：目录条据此跳转
      if (this.blockIdx >= 0 && this.block.level <= 2) {
        this.onAnchor(this.blockIdx, this.lenToNum(newValue.position.y));
      }
    })
  }

  @Builder
  CodeBlock() {
    Column() {
      Row({ space: 6 }) {
        Row().width(10).height(10).borderRadius(5).backgroundColor('#FF5F56')
        Row().width(10).height(10).borderRadius(5).backgroundColor('#FFBD2E')
        Row().width(10).height(10).borderRadius(5).backgroundColor('#27C93F')
        Text(this.block.lang !== '' ? this.block.lang : 'text')
          .fontSize(12).fontColor('#8B949E').fontFamily('monospace').margin({ left: 6 })
        Blank()
        Stack() {
          Row()
            .width(11).height(11).borderRadius(2.5)
            .border({ width: 1.2, color: '#AEB6C2' })
            .offset({ x: -3, y: -3 })
          Row()
            .width(11).height(11).borderRadius(2.5)
            .border({ width: 1.2, color: '#AEB6C2' })
            .offset({ x: 3, y: 3 })
        }
        .width(28).height(28).borderRadius(8)
        .onClick(() => { this.copyText(this.block.text); })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor('#161B22')

      Scroll() {
        Text(this.block.text)
          .fontSize(12.5).fontColor('#D6DBE2').fontFamily('monospace')
          .lineHeight(19)
          .padding(14)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Start)
      .width('100%')
      .backgroundColor('#0D1117')
    }
    .width('100%').borderRadius(12).clip(true)
    .margin({ top: 6, bottom: 6 })
  }

  @Builder
  NoteBlock() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Row()
          .width(3.5).height(13).borderRadius(2)
          .backgroundColor(this.notePalette().fg)
        Text(this.noteTitle())
          .fontSize(12).fontWeight(FontWeight.Bold)
          .fontColor(this.notePalette().fg)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      ForEach(this.block.blocks, (child: FastapiBlock) => {
        this.ChildBlock(child)
      }, (child: FastapiBlock, idx: number) => `note_${this.blockIdx}_${idx}_${this.lang}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .backgroundColor(this.notePalette().bg)
    .borderRadius(Ui.rBlock)
    .border({ width: { left: 3 }, color: this.notePalette().fg })
    .margin({ top: 8, bottom: 8 })
  }

  @Builder
  DetBlock() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.block.summary !== '' ? this.block.summary : this.t('详情', 'Details'))
          .fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.colors().text1)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.detOpen ? '▾' : '▸')
          .fontSize(13).fontColor(this.colors().text3)
      }
      .width('100%')
      .onClick(() => {
        Haptic.tap();
        this.getUIContext().animateTo({ duration: 180, curve: Curve.Friction }, () => {
          this.detOpen = !this.detOpen;
        });
      })

      if (this.detOpen) {
        ForEach(this.block.blocks, (child: FastapiBlock) => {
          this.ChildBlock(child)
        }, (child: FastapiBlock, idx: number) => `det_${this.blockIdx}_${idx}_${this.lang}_${this.detOpen}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rBlock)
    .border({ width: 1, color: this.colors().border })
    .margin({ top: 6, bottom: 6 })
  }

  @Builder
  ListBlock() {
    Column({ space: 7 }) {
      ForEach(this.block.items, (item: FastapiSeg[], i: number) => {
        Row({ space: 8 }) {
          Text(this.block.ordered === 1 ? `${i + 1}.` : '•')
            .fontSize(13).fontColor(this.colors().text3).fontFamily('monospace')
          FaSegText({
            segs: item,
            textColor: this.colors().text2,
            codeColor: this.colors().accent,
            codeBg: this.colors().accentSoft,
            linkColor: this.colors().accent,
            sizeFp: 13.5,
            lineH: 21,
            onLink: (href: string): void => { this.onLink(href); }
          })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (item: FastapiSeg[], i: number) => `${this.blockIdx}_${i}_${item.length}_${this.lang}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 4, bottom: 4 })
  }

  @Builder
  TableBlock() {
    Column({ space: 8 }) {
      if (this.block.headers.length > 0) {
        Text(this.block.headers.join(' · '))
          .fontSize(11).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3).fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      ForEach(this.block.rows, (row: string[], ri: number) => {
        Column({ space: 5 }) {
          ForEach(row, (cell: string, ci: number) => {
            Row({ space: 8 }) {
              if (ci < this.block.headers.length) {
                Text(this.block.headers[ci])
                  .fontSize(11).fontColor(this.colors().text3)
                  .width(84)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              Text(cell !== '' ? cell : '-')
                .fontSize(12.5).lineHeight(18)
                .fontColor(this.colors().text2)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (cell: string, ci: number) => `${this.blockIdx}_r${ri}_c${ci}_${cell.length}_${this.lang}`)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.colors().surface2)
        .borderRadius(10)
      }, (row: string[], ri: number) => `${this.blockIdx}_r${ri}_${row.length}_${this.lang}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 8, bottom: 8 })
  }

  @Builder
  QuoteBlock() {
    Column({ space: 6 }) {
      FaSegText({
        segs: this.block.segs,
        textColor: this.colors().text2,
        codeColor: this.colors().accent,
        codeBg: this.colors().accentSoft,
        linkColor: this.colors().accent,
        sizeFp: 13,
        lineH: 20,
        onLink: (href: string): void => { this.onLink(href); }
      })
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 4, top: 4, bottom: 4 })
    .border({ width: { left: 3 }, color: this.colors().accent })
    .margin({ top: 6, bottom: 6 })
  }
}
