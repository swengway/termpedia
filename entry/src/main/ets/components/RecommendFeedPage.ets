import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { Command, emptyCommand } from '../model/Command';
import { PldbSummary, emptyPldbSummary, pldbTagLabel } from '../model/Pldb';
import { OhosDoc, emptyOhosDoc } from '../model/Ohos';
import { FastapiPageSummary, emptyFastapiPageSummary } from '../model/Fastapi';
import { SpringPageSummary, emptySpringPageSummary } from '../model/Spring';
import { categoryName } from '../common/Categories';
import { CommandRepository } from '../data/CommandRepository';
import { PldbRepository } from '../data/PldbRepository';
import { OhosRepository } from '../data/OhosRepository';
import { FastapiRepository } from '../data/FastapiRepository';
import { SpringRepository } from '../data/SpringRepository';
import { MorphBarLogic } from './MorphTabBar';

// ===== 推荐流条目模型 =====
// kind 标记内容来源，后续新增板块只需扩展枚举 + 对应卡片
export enum FeedKind {
  BANNER = 0,    // 数据总览横幅（固定在流首，不参与随机混排）
  COMMAND = 1,   // Linux 命令
  LANGUAGE = 2,  // 编程语言（PLDB）
  OHOS_DOC = 3,  // OpenHarmony 文档
  TRIVIA = 4,    // 「你知道吗」特色内容
  FASTAPI_DOC = 5, // FastAPI 文档
  SPRING_DOC = 6 // Spring Boot 文档
}

export class FeedItem {
  kind: FeedKind = FeedKind.BANNER;
  key: string = '';
  cmd: Command = emptyCommand();
  langItem: PldbSummary = emptyPldbSummary();
  doc: OhosDoc = emptyOhosDoc();
  faPage: FastapiPageSummary = emptyFastapiPageSummary();
  spPage: SpringPageSummary = emptySpringPageSummary();
  triviaMode: number = 0; // 0 = 语言诞生 1 = 语言规模 2 = 文档接口数
}

// LazyForEach 数据源：支持整体重载（刷新/换一批）与尾部增量追加（触底加载）
export class FeedDataSource implements IDataSource {
  private items: FeedItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): FeedItem {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  setItems(items: FeedItem[]): void {
    this.items = items;
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }

  append(items: FeedItem[]): void {
    if (items.length === 0) {
      return;
    }
    const base: number = this.items.length;
    this.items = this.items.concat(items);
    for (const listener of this.listeners) {
      for (let i = 0; i < items.length; i++) {
        listener.onDataAdd(base + i);
      }
    }
  }
}

// 数字缩写：中文 万/亿，英文 K/M
export function feedFmtCount(n: number, lang: Lang): string {
  if (lang === Lang.ZH) {
    if (n >= 100000000) {
      return feedTrimZero(n / 100000000) + '亿';
    }
    if (n >= 10000) {
      return feedTrimZero(n / 10000) + '万';
    }
  } else {
    if (n >= 1000000) {
      return feedTrimZero(n / 1000000) + 'M';
    }
    if (n >= 1000) {
      return feedTrimZero(n / 1000) + 'K';
    }
  }
  return `${n}`;
}

function feedTrimZero(v: number): string {
  const s: string = v.toFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

// '@ohos.rpc (RPC通信)' → '@ohos.rpc'
export function feedDocBaseName(title: string): string {
  const pos: number = title.indexOf(' (');
  return pos > 0 ? title.substring(0, pos) : title;
}

// ===== 推荐流卡片（按 kind 分发到对应样式，按压辉光/点击跳转自理） =====
@Component
struct FeedCard {
  item: FeedItem = new FeedItem();
  statsCommands: number = 0;
  statsLanguages: number = 0;
  statsDocs: number = 0;
  statsFastapiPages: number = 0;
  statsSpringPages: number = 0;
  onShuffle: () => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedCmd') selectedCmd: Command = emptyCommand();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  // 首页板块横滑进行中/刚结束：拦截点击，避免滑动被识别成点按
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;
  @State private pressed: boolean = false;

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private swipeBlocked(): boolean {
    return this.swipeActive || (Date.now() - this.swipeEndAt) < 400;
  }

  // 按压态视觉：辉光背景 + 描边 + 投影增强 + 轻微缩放
  private cardBg(): ResourceColor {
    if (this.pressed && this.pressGlow) {
      return Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16);
    }
    return this.colors().surface;
  }

  private triviaText(item: FeedItem): string {
    if (item.triviaMode === 2) {
      const base: string = feedDocBaseName(item.doc.title);
      if (this.lang === Lang.ZH) {
        return `OpenHarmony 文档「${base}」共收录 ${item.doc.apiCount} 个接口说明。`;
      }
      return `The OpenHarmony doc "${base}" documents ${item.doc.apiCount} APIs.`;
    }
    const s: PldbSummary = item.langItem;
    if (item.triviaMode === 1 && s.usersEstimate > 0) {
      if (this.lang === Lang.ZH) {
        return `「${s.name}」全球约有 ${feedFmtCount(s.usersEstimate, this.lang)} 名使用者` +
          (s.rank > 0 ? `，PLDB 排名第 ${s.rank} 位。` : '。');
      }
      return `"${s.name}" has about ${feedFmtCount(s.usersEstimate, this.lang)} users worldwide` +
        (s.rank > 0 ? `, ranked #${s.rank} on PLDB.` : '.');
    }
    if (this.lang === Lang.ZH) {
      return `「${s.name}」诞生于 ${s.appeared} 年，由 ${s.creators} 创造。`;
    }
    return `${s.name} was created in ${s.appeared} by ${s.creators}.`;
  }

  build() {
    if (this.item.kind === FeedKind.BANNER) {
      this.BannerCard()
    } else if (this.item.kind === FeedKind.COMMAND) {
      this.CommandFeedCard()
    } else if (this.item.kind === FeedKind.LANGUAGE) {
      this.LanguageFeedCard()
    } else if (this.item.kind === FeedKind.OHOS_DOC) {
      this.DocFeedCard()
    } else if (this.item.kind === FeedKind.FASTAPI_DOC) {
      this.FaDocFeedCard()
    } else if (this.item.kind === FeedKind.SPRING_DOC) {
      this.SpDocFeedCard()
    } else {
      this.TriviaCard()
    }
  }

  // 流首横幅：库容统计 + 换一批入口
  @Builder
  BannerCard() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(this.t('为你推荐', 'For You'))
            .fontSize(20).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().text1)
          Text(this.t('每次打开都有新发现', 'Something new every time'))
            .fontSize(11.5).fontColor(this.colors().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(14).fontColor([this.colors().accent])
          Text(this.t('换一批', 'Shuffle'))
            .fontSize(12.5).fontWeight(FontWeight.Medium)
            .fontColor(this.colors().accent)
        }
        .padding({ left: 13, right: 13, top: 9, bottom: 9 })
        .backgroundColor(this.colors().accentSoft)
        .borderRadius(999)
        .onClick(() => { this.onShuffle(); })
      }
      .width('100%')

      // 5 项统计单行排布：标签短名 + 文本钳制（maxLines + 居中），列宽 layoutWeight 均分
      Row({ space: 8 }) {
        this.StatBlock(feedFmtCount(this.statsCommands, this.lang), this.t('命令', 'cmds'))
        this.StatBlock(feedFmtCount(this.statsLanguages, this.lang), this.t('语言', 'langs'))
        this.StatBlock(feedFmtCount(this.statsDocs, this.lang), this.t('文档', 'docs'))
        this.StatBlock(feedFmtCount(this.statsFastapiPages, this.lang), 'FastAPI')
        this.StatBlock(feedFmtCount(this.statsSpringPages, this.lang), 'Spring')
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rCard)
    .border({ width: 1.5, color: Color.Transparent })
    .shadow({
      radius: 16,
      color: Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: 6
    })
    .margin({ bottom: Ui.gapM })
  }

  // 单项统计：数值在上（mono accent）、标签在下；文本钳制在列宽内居中，超出省略
  @Builder
  StatBlock(value: string, label: string) {
    Column({ space: 3 }) {
      Text(value)
        .fontSize(18).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent).fontFamily('monospace')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%').textAlign(TextAlign.Center)
      Text(label)
        .fontSize(10.5).fontColor(this.colors().text3)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%').textAlign(TextAlign.Center)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  CommandFeedCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.t('命令', 'Command'))
          .fontSize(10.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(Ui.rChip)
        if (!this.item.cmd.hasChinese) {
          Text('EN')
            .fontSize(10).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().amber)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.colors().amberBg)
            .borderRadius(6)
        }
        Blank()
        Text(categoryName(this.item.cmd.category, this.lang))
          .fontSize(12).fontColor(this.colors().text3).maxLines(1)
      }
      .width('100%')

      Text(this.item.cmd.name)
        .fontSize(20).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.item.cmd.tagline !== '') {
        Text(this.item.cmd.tagline)
          .fontSize(13.5).lineHeight(19)
          .fontColor(this.item.cmd.hasChinese ? this.colors().text2 : this.colors().amber)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Row()
            .width(7).height(7).borderRadius(3.5)
            .backgroundColor(this.colors().accent)
          Text(this.t('查看详情', 'View details'))
            .fontSize(12.5).fontColor(this.colors().text2)
        }
        .layoutWeight(1)

        if (this.item.cmd.packagesUpdated !== '') {
          Text(this.item.cmd.packagesUpdated)
            .fontSize(12).fontColor(this.colors().text3).maxLines(1)
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.cardBg())
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.selectedCmd = this.item.cmd;
      this.pathStack.pushPathByName('CommandDetail', this.item.cmd);
    })
  }

  @Builder
  LanguageFeedCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.t('语言', 'Language'))
          .fontSize(10.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().amber)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().amberBg)
          .borderRadius(Ui.rChip)
        Blank()
        if (this.item.langItem.primaryTag !== '') {
          Text(pldbTagLabel(this.item.langItem.primaryTag, this.lang))
            .fontSize(12).fontColor(this.colors().text3).maxLines(1)
        }
      }
      .width('100%')

      Text(this.item.langItem.name)
        .fontSize(19).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.item.langItem.summary !== '') {
        Text(this.item.langItem.summary)
          .fontSize(13.5).lineHeight(19)
          .fontColor(this.colors().text2)
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: 12 }) {
        if (this.item.langItem.appeared > 0) {
          this.LangStat(this.lang === Lang.ZH
            ? `${this.item.langItem.appeared} 年诞生`
            : `since ${this.item.langItem.appeared}`)
        }
        if (this.item.langItem.rank > 0) {
          this.LangStat(`PLDB #${this.item.langItem.rank}`)
        }
        if (this.item.langItem.usersEstimate > 0) {
          this.LangStat(`${feedFmtCount(this.item.langItem.usersEstimate, this.lang)} ${this.t('使用者', 'users')}`)
        }
        Blank()
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.cardBg())
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('PldbDetail', this.item.langItem.id);
    })
  }

  @Builder
  LangStat(text: string) {
    Text(text)
      .fontSize(11.5).fontColor(this.colors().text3)
      .fontFamily('monospace').maxLines(1)
  }

  @Builder
  DocFeedCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('OpenHarmony')
          .fontSize(10.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(Ui.rChip)
        Blank()
        Text(this.item.doc.category)
          .fontSize(12).fontColor(this.colors().text3).maxLines(1)
      }
      .width('100%')

      Text(this.item.doc.title)
        .fontSize(16.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.item.doc.description !== '') {
        Text(this.item.doc.description)
          .fontSize(12.5).lineHeight(18)
          .fontColor(this.colors().text2)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.item.doc.importStmt !== '') {
        Text(this.item.doc.importStmt)
          .fontSize(11.5).fontColor(this.colors().accent).fontFamily('monospace')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(8)
      }

      Row({ space: 8 }) {
        if (this.item.doc.kitDisplay !== '') {
          Text(this.item.doc.kitDisplay)
            .fontSize(10.5).fontColor(this.colors().text2)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (this.item.doc.apiCount > 0) {
          Text(`${this.item.doc.apiCount} API`)
            .fontSize(11.5).fontColor(this.colors().text3)
            .fontFamily('monospace')
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.cardBg())
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('OhosDoc', this.item.doc.id);
    })
  }

  // FastAPI 文档卡：分区 + 标题 + 摘要 + 目录路径，点击进入文档详情
  @Builder
  FaDocFeedCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('FastAPI')
          .fontSize(10.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(Ui.rChip)
        Blank()
        if (this.item.faPage.section !== '') {
          Text(this.item.faPage.section)
            .fontSize(12).fontColor(this.colors().text3)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')

      Text(this.item.faPage.title)
        .fontSize(16.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.item.faPage.description !== '') {
        Text(this.item.faPage.description)
          .fontSize(12.5).lineHeight(18)
          .fontColor(this.colors().text2)
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: 8 }) {
        if (this.item.faPage.pathTitles.length > 0) {
          Text(this.item.faPage.pathTitles.join(' › '))
            .fontSize(10.5).fontColor(this.colors().text3)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (this.item.faPage.blockCount > 0) {
          Text(`${this.item.faPage.blockCount} blk`)
            .fontSize(11.5).fontColor(this.colors().text3)
            .fontFamily('monospace')
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.cardBg())
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('FastapiDoc', this.item.faPage.id);
    })
  }

  // Spring Boot 文档卡：分区 + 标题 + 摘要 + 目录路径，点击进入文档详情
  @Builder
  SpDocFeedCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('Spring Boot')
          .fontSize(10.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(Ui.rChip)
        Blank()
        if (this.item.spPage.section !== '') {
          Text(this.item.spPage.section)
            .fontSize(12).fontColor(this.colors().text3)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')

      Text(this.item.spPage.title)
        .fontSize(16.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.item.spPage.description !== '') {
        Text(this.item.spPage.description)
          .fontSize(12.5).lineHeight(18)
          .fontColor(this.colors().text2)
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: 8 }) {
        if (this.item.spPage.pathTitles.length > 0) {
          Text(this.item.spPage.pathTitles.join(' › '))
            .fontSize(10.5).fontColor(this.colors().text3)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (this.item.spPage.blockCount > 0) {
          Text(`${this.item.spPage.blockCount} blk`)
            .fontSize(11.5).fontColor(this.colors().text3)
            .fontFamily('monospace')
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.cardBg())
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('SpringDoc', this.item.spPage.id);
    })
  }

  // 「你知道吗」特色卡：从本批数据里提炼的一句话冷知识
  @Builder
  TriviaCard() {
    Column({ space: 8 }) {
      Row({ space: 7 }) {
        Row()
          .width(4).height(14).borderRadius(2)
          .backgroundColor(this.colors().accent)
        Text(this.t('你知道吗', 'Did you know'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent)
        Blank()
      }
      .width('100%')

      Text(this.triviaText(this.item))
        .fontSize(13.5).lineHeight(20)
        .fontColor(this.colors().text2)

      Row() {
        Blank()
        Text(this.t('查看', 'View') + ' ›')
          .fontSize(12).fontColor(this.colors().accent)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.pressed && this.pressGlow
      ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
      : this.colors().accentSoft)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(this.colors().accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: Ui.gapM })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      if (this.item.triviaMode === 2) {
        this.pathStack.pushPathByName('OhosDoc', this.item.doc.id);
      } else {
        this.pathStack.pushPathByName('PldbDetail', this.item.langItem.id);
      }
    })
  }
}

// ===== 推荐页（首页板块 0）=====
// 混排信息流：命令 / 语言 / OpenHarmony 文档 / FastAPI 文档 / Spring Boot 文档
// 按配额随机交错 + 特色冷知识卡，
// 下拉刷新或点「换一批」整体换一批（每次进入 app 也会重新抽取），
// 滚动触底自动追加下一批，流内同 id 不重复。
@Component
export struct RecommendFeedPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State refreshing: boolean = false;
  @State loading: boolean = true;
  @State loadingMore: boolean = false;
  @State statsCommands: number = 0;
  @State statsLanguages: number = 0;
  @State statsDocs: number = 0;
  @State statsFastapiPages: number = 0;
  @State statsSpringPages: number = 0;
  // —— 底部形态栏联动（与 HomePage 同一套逻辑，listId = recommend）——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'recommend';
  private lastScrollY: number = 0;
  private bottomBounce: boolean = false;
  private pullUp: number = 0;
  private pullDown: number = 0;
  @StorageProp('tabListTail') tabListTail: number = 100;

  private static readonly FEED_BATCH: number = 33; // 10 命令 + 8 语言 + 5 文档 + 5 FastAPI + 5 Spring
  private dataSource: FeedDataSource = new FeedDataSource();
  private scroller: Scroller = new Scroller();
  private batchNo: number = 0;
  private usedCmdIds: Set<string> = new Set<string>();
  private usedLangIds: Set<string> = new Set<string>();
  private usedDocIds: Set<string> = new Set<string>();
  private usedFaIds: Set<string> = new Set<string>();
  private usedSpIds: Set<string> = new Set<string>();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  aboutToAppear(): void {
    this.reload();
  }

  onLangChanged(): void {
    this.reload();
  }

  // 首次进入 / 切语言：先备好统计再抽首批内容，横幅首帧即有正确数字
  private async reload(): Promise<void> {
    this.loading = true;
    this.usedCmdIds.clear();
    this.usedLangIds.clear();
    this.usedDocIds.clear();
    this.usedFaIds.clear();
    this.usedSpIds.clear();
    try {
      await this.loadStats();
      const items: FeedItem[] = await this.buildBatch(RecommendFeedPage.FEED_BATCH);
      this.dataSource.setItems(this.withBanner(items));
    } catch (err) {
      this.dataSource.setItems(this.withBanner([]));
    }
    this.loading = false;
  }

  private async loadStats(): Promise<void> {
    this.statsCommands = await CommandRepository.instance.countAll();
    this.statsLanguages = await PldbRepository.instance.countAll();
    this.statsDocs = await OhosRepository.instance.countDocs();
    this.statsFastapiPages = await FastapiRepository.instance.countAll(this.lang);
    this.statsSpringPages = await SpringRepository.instance.countAll(this.lang);
  }

  private withBanner(items: FeedItem[]): FeedItem[] {
    const banner: FeedItem = new FeedItem();
    banner.kind = FeedKind.BANNER;
    banner.key = `banner_${this.batchNo}`;
    const result: FeedItem[] = [banner];
    for (const it of items) {
      result.push(it);
    }
    return result;
  }

  // 下拉刷新 / 横幅「换一批」：清空已用集合整体换一批（统计保留）
  private async refreshFeed(): Promise<void> {
    this.usedCmdIds.clear();
    this.usedLangIds.clear();
    this.usedDocIds.clear();
    this.usedFaIds.clear();
    this.usedSpIds.clear();
    try {
      const items: FeedItem[] = await this.buildBatch(RecommendFeedPage.FEED_BATCH);
      this.batchNo++;
      this.dataSource.setItems(this.withBanner(items));
    } catch (err) {
      // 失败保留旧内容
    }
    this.refreshing = false;
  }

  private shuffleNow(): void {
    if (this.loading || this.refreshing) {
      return;
    }
    Haptic.tap();
    this.refreshing = true;
    this.refreshFeed();
  }

  // 滚动触底：追加下一批（不清已用集合，保证流内不重复）
  private async loadMore(): Promise<void> {
    if (this.loading || this.loadingMore) {
      return;
    }
    this.loadingMore = true;
    try {
      const items: FeedItem[] = await this.buildBatch(RecommendFeedPage.FEED_BATCH);
      this.batchNo++;
      this.dataSource.append(items);
    } catch (err) {
      // 追加失败静默，下次触底重试
    }
    this.loadingMore = false;
  }

  // 生成一批混排内容：命令 / 语言 / OpenHarmony 文档 / FastAPI 文档 / Spring Boot 文档
  // 按配额随机交错（批 33 ≈ 10 命令 + 8 语言 + 5 文档 + 5 FastAPI + 5 Spring），
  // 每次从对应池随机抽取直到抽空（配额由池大小保证，顺序完全随机），
  // 再插入 2 条「你知道吗」特色卡
  private async buildBatch(size: number): Promise<FeedItem[]> {
    const cmdCount: number = Math.max(1, Math.round(size * 0.30));
    const langCount: number = Math.max(1, Math.round(size * 0.24));
    const docCount: number = Math.max(1, Math.round(size * 0.15));
    const faCount: number = Math.max(1, Math.round(size * 0.15));
    const spCount: number = Math.max(1, size - cmdCount - langCount - docCount - faCount);
    // 超量抽取：过滤掉本流已出现过的 id 后仍够数
    const rawCmds: Command[] =
      await CommandRepository.instance.listRandom(this.lang, cmdCount + 6);
    const rawLangs: PldbSummary[] =
      await PldbRepository.instance.listRandom(this.lang, langCount + 4);
    const rawDocs: OhosDoc[] =
      await OhosRepository.instance.listRandomDocs(this.lang, docCount + 4);
    const rawFaPages: FastapiPageSummary[] =
      await FastapiRepository.instance.listRandomPages(this.lang, faCount + 4);
    const rawSpPages: SpringPageSummary[] =
      await SpringRepository.instance.listRandomPages(this.lang, spCount + 4);
    const cmds: Command[] = this.filterUnusedCmds(rawCmds);
    const langs: PldbSummary[] = this.filterUnusedLangs(rawLangs);
    const docs: OhosDoc[] = this.filterUnusedDocs(rawDocs);
    const fas: FastapiPageSummary[] = this.filterUnusedFaPages(rawFaPages);
    const sps: SpringPageSummary[] = this.filterUnusedSpPages(rawSpPages);

    const items: FeedItem[] = [];
    while (cmds.length + langs.length + docs.length + fas.length + sps.length > 0) {
      const pick: number =
        Math.floor(Math.random() * (cmds.length + langs.length + docs.length + fas.length + sps.length));
      if (pick < cmds.length) {
        const c: Command = cmds[pick];
        cmds.splice(pick, 1);
        items.push(this.cmdItem(c));
      } else if (pick < cmds.length + langs.length) {
        const idx: number = pick - cmds.length;
        const s: PldbSummary = langs[idx];
        langs.splice(idx, 1);
        items.push(this.langFeedItem(s));
      } else if (pick < cmds.length + langs.length + docs.length) {
        const idx: number = pick - cmds.length - langs.length;
        const d: OhosDoc = docs[idx];
        docs.splice(idx, 1);
        items.push(this.docFeedItem(d));
      } else if (pick < cmds.length + langs.length + docs.length + fas.length) {
        const idx: number = pick - cmds.length - langs.length - docs.length;
        const p: FastapiPageSummary = fas[idx];
        fas.splice(idx, 1);
        items.push(this.faFeedItem(p));
      } else {
        const idx: number = pick - cmds.length - langs.length - docs.length - fas.length;
        const p: SpringPageSummary = sps[idx];
        sps.splice(idx, 1);
        items.push(this.spFeedItem(p));
      }
    }
    this.insertTrivia(items, rawLangs, rawDocs);
    return items;
  }

  private filterUnusedCmds(list: Command[]): Command[] {
    const result: Command[] = [];
    for (const c of list) {
      if (!this.usedCmdIds.has(c.id)) {
        result.push(c);
      }
    }
    return result;
  }

  private filterUnusedLangs(list: PldbSummary[]): PldbSummary[] {
    const result: PldbSummary[] = [];
    for (const s of list) {
      if (!this.usedLangIds.has(s.id)) {
        result.push(s);
      }
    }
    return result;
  }

  private filterUnusedDocs(list: OhosDoc[]): OhosDoc[] {
    const result: OhosDoc[] = [];
    for (const d of list) {
      if (!this.usedDocIds.has(d.id)) {
        result.push(d);
      }
    }
    return result;
  }

  private filterUnusedFaPages(list: FastapiPageSummary[]): FastapiPageSummary[] {
    const result: FastapiPageSummary[] = [];
    for (const p of list) {
      if (!this.usedFaIds.has(p.id)) {
        result.push(p);
      }
    }
    return result;
  }

  private filterUnusedSpPages(list: SpringPageSummary[]): SpringPageSummary[] {
    const result: SpringPageSummary[] = [];
    for (const p of list) {
      if (!this.usedSpIds.has(p.id)) {
        result.push(p);
      }
    }
    return result;
  }

  private cmdItem(c: Command): FeedItem {
    this.usedCmdIds.add(c.id);
    const item: FeedItem = new FeedItem();
    item.kind = FeedKind.COMMAND;
    item.key = `c_${c.id}`;
    item.cmd = c;
    return item;
  }

  private langFeedItem(s: PldbSummary): FeedItem {
    this.usedLangIds.add(s.id);
    const item: FeedItem = new FeedItem();
    item.kind = FeedKind.LANGUAGE;
    item.key = `l_${s.id}`;
    item.langItem = s;
    return item;
  }

  private docFeedItem(d: OhosDoc): FeedItem {
    this.usedDocIds.add(d.id);
    const item: FeedItem = new FeedItem();
    item.kind = FeedKind.OHOS_DOC;
    item.key = `d_${d.id}`;
    item.doc = d;
    return item;
  }

  private faFeedItem(p: FastapiPageSummary): FeedItem {
    this.usedFaIds.add(p.id);
    const item: FeedItem = new FeedItem();
    item.kind = FeedKind.FASTAPI_DOC;
    item.key = `f_${p.id}`;
    item.faPage = p;
    return item;
  }

  private spFeedItem(p: SpringPageSummary): FeedItem {
    this.usedSpIds.add(p.id);
    const item: FeedItem = new FeedItem();
    item.kind = FeedKind.SPRING_DOC;
    item.key = `s_${p.id}`;
    item.spPage = p;
    return item;
  }

  // 特色内容：从本批原始数据里挑最多 2 条「你知道吗」，插入流中随机位置（避开流首）
  private insertTrivia(items: FeedItem[], rawLangs: PldbSummary[], rawDocs: OhosDoc[]): void {
    let inserted: number = 0;
    for (const s of rawLangs) {
      if (inserted >= 2) {
        break;
      }
      if (this.usedLangIds.has(s.id) || s.appeared <= 0 || s.creators === '') {
        continue;
      }
      const item: FeedItem = new FeedItem();
      item.kind = FeedKind.TRIVIA;
      item.key = `tl_${this.batchNo}_${s.id}`;
      item.langItem = s;
      item.triviaMode = s.usersEstimate > 0 && Math.random() < 0.5 ? 1 : 0;
      this.usedLangIds.add(s.id);
      this.insertAtRandomPos(items, item);
      inserted++;
    }
    for (const d of rawDocs) {
      if (inserted >= 2) {
        break;
      }
      if (this.usedDocIds.has(d.id) || d.apiCount < 10) {
        continue;
      }
      const item: FeedItem = new FeedItem();
      item.kind = FeedKind.TRIVIA;
      item.key = `td_${this.batchNo}_${d.id}`;
      item.doc = d;
      item.triviaMode = 2;
      this.usedDocIds.add(d.id);
      this.insertAtRandomPos(items, item);
      inserted++;
    }
  }

  private insertAtRandomPos(items: FeedItem[], item: FeedItem): void {
    const minPos: number = 2;
    const pos: number = minPos + Math.floor(Math.random() * (items.length - minPos + 1));
    items.splice(Math.min(pos, items.length), 0, item);
  }

  // ===== 底部形态栏联动（同 HomePage）=====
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
    this.lastScrollY = this.scroller.currentOffset().yOffset;
    this.pullUp = 0;
    this.pullDown = 0;
    AppStorage.setOrCreate('backTopMode', this.lastScrollY > MorphBarLogic.COLLAPSE_Y);
  }

  private onBackTopTick(): void {
    if (this.isActiveList()) {
      this.scrollToTop();
    }
  }

  build() {
    Stack() {
      Column() {
        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: 0, scroller: this.scroller }) {
            LazyForEach(this.dataSource, (item: FeedItem) => {
              ListItem() {
                FeedCard({
                  item: item,
                  statsCommands: this.statsCommands,
                  statsLanguages: this.statsLanguages,
                  statsDocs: this.statsDocs,
                  statsFastapiPages: this.statsFastapiPages,
                  statsSpringPages: this.statsSpringPages,
                  onShuffle: () => { this.shuffleNow(); }
                })
              }
            }, (item: FeedItem) => `${item.key}_${this.lang}`)
            ListItem() {
              Column({ space: 10 }) {
                if (this.loadingMore) {
                  LoadingProgress()
                    .width(26).height(26)
                    .color(this.colors().text3)
                  Text(this.t('正在加载更多', 'Loading more'))
                    .fontSize(12).fontColor(this.colors().text3)
                }
                Row().width('100%').height(this.tabListTail)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
            }
          }
          .width('100%').height('100%')
          .padding({ left: Ui.padPage, right: Ui.padPage, top: 4 })
          .scrollBar(BarState.Off)
          .cachedCount(4)
          .onScroll(() => { this.onListScroll(); })
          .onReachEnd(() => {
            this.bottomBounce = true;
            this.loadMore();
          })
          .onScrollStop(() => {
            this.bottomBounce = false;
            this.pullUp = 0;
            this.pullDown = 0;
          })
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => { this.refreshFeed(); })
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)

      // 首次加载/数据库初始化中的提示，避免用户误以为卡死
      if (this.loading) {
        Column({ space: 14 }) {
          LoadingProgress().width(52).height(52).color(this.colors().accent)
          Text(this.t('正在为你挑选内容…', 'Picking content for you…'))
            .fontSize(14).fontColor(this.colors().text2)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(Ui.a(this.colors().bg, 0.88))
      }
    }
    .width('100%').height('100%')
  }
}
