import {
  PldbDetailData, PldbStatTile, PldbLinkItem, PldbRelationGroup,
  PldbBookRow, PldbNewsRow, pldbTagLabel
} from '../model/Pldb';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { PldbRepository } from '../data/PldbRepository';
import { AppContext } from '../common/AppContext';
import { UserStore, FavKind } from '../data/UserStore';
import { pasteboard } from '@kit.BasicServicesKit';

/**
 * PLDB 条目详情：每层持有自己的 id（从路由参数取得），
 * 详情跳详情（关系 chip）时各层互不覆盖。
 */
@Component
export struct PldbDetailPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：正文滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State loaded: boolean = false;
  @State notFound: boolean = false;
  @State detail: PldbDetailData = new PldbDetailData();
  @State isFav: boolean = false;
  // 详情页收藏变更后自增，驱动收藏页刷新
  @Consume('favVersion') favVersion: number = 0;

  private targetId: string = '';
  private nameMap: Map<string, string> = new Map<string, string>();
  private detailScroller: Scroller = new Scroller();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private relName(id: string): string {
    const n: string | undefined = this.nameMap.get(id);
    return n === undefined ? id : n;
  }

  private onLangChanged(): void {
    if (this.targetId !== '') {
      this.loadDetail();
    }
  }

  private async loadDetail(): Promise<void> {
    if (this.targetId === '') {
      this.notFound = true;
      this.loaded = true;
      return;
    }
    try {
      const raw: string = await PldbRepository.instance.getRawById(this.targetId, this.lang);
      if (raw === '') {
        this.notFound = true;
      } else {
        const d: PldbDetailData | null = PldbDetailData.fromRaw(raw);
        if (d === null) {
          this.notFound = true;
        } else {
          this.detail = d;
          this.notFound = false;
        }
        this.nameMap = await PldbRepository.instance.getNameMap(this.lang);
      }
    } catch (err) {
      this.notFound = true;
    }
    this.loaded = true;
  }

  private openRelation(id: string): void {
    Haptic.tap();
    this.pathStack.pushPathByName('PldbDetail', id);
  }

  private async loadFavState(): Promise<void> {
    if (this.targetId === '') {
      return;
    }
    this.isFav = await UserStore.instance.isFavorite(FavKind.PLDB, this.targetId);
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
        await UserStore.instance.addFavorite(FavKind.PLDB, this.targetId);
      } else {
        await UserStore.instance.removeFavorite(FavKind.PLDB, this.targetId);
      }
      this.isFav = target;
      this.favVersion += 1;
    } catch (err) {
      console.error('收藏操作失败');
    }
  }

  private openUrl(url: string): void {
    if (url === '') {
      return;
    }
    Haptic.tap();
    const ctx = AppContext.get();
    if (ctx === null) {
      return;
    }
    try {
      ctx.openLink(url, { appLinkingOnly: false }).catch(() => {
        this.toast(this.t('无法打开链接', 'Cannot open link'));
      });
    } catch (err) {
      this.toast(this.t('无法打开链接', 'Cannot open link'));
    }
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
      Scroll(this.detailScroller) {
        Column() {
          this.TopBar()

          if (!this.loaded) {
            Column({ space: 14 }) {
              LoadingProgress().width(44).height(44).color(this.colors().accent)
              Text(this.t('正在加载…', 'Loading…'))
                .fontSize(14).fontColor(this.colors().text2)
            }
            .width('100%')
            .padding({ top: 120 })
          } else if (this.notFound) {
            Column({ space: 12 }) {
              Text('?')
                .fontSize(34).fontColor(this.colors().text3)
              Text(this.t('未找到该条目', 'Entry not found'))
                .fontSize(15).fontColor(this.colors().text2)
            }
            .width('100%')
            .padding({ top: 120 })
          } else {
            this.TitleBlock()

            if (this.detail.summary !== '') {
              Text(this.detail.summary)
                .fontSize(14.5).fontColor(this.colors().text2).lineHeight(22)
                .width('100%').margin({ top: 12 })
            }

            if (this.detail.stats.length > 0) {
              this.SectionTitle('热度数据', 'Popularity')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.detail.stats, (tile: PldbStatTile) => {
                  this.StatTile(tile)
                }, (tile: PldbStatTile) => `${tile.en}_${tile.value}`)
              }
              .width('100%')
            }

            if (this.detail.example !== '') {
              this.SectionTitle('示例代码', 'Example')
              this.TermBlock('Hello World', this.detail.example)
            }

            if (this.detail.relations.length > 0) {
              this.SectionTitle('语言关系', 'Relations')
              Column({ space: 14 }) {
                ForEach(this.detail.relations, (group: PldbRelationGroup) => {
                  this.RelationBlock(group)
                }, (group: PldbRelationGroup) => `${group.key}_${group.ids.length}`)
              }
              .width('100%')
            }

            if (this.detail.features.length > 0) {
              this.SectionTitle('语言特性', 'Features')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.detail.features, (f: string) => {
                  Text(f)
                    .fontSize(12.5).fontColor(this.colors().text2)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.colors().surface2)
                    .borderRadius(8)
                    .margin({ right: 8, bottom: 8 })
                }, (f: string) => f)
              }
              .width('100%')
            }

            if (this.detail.tokens.length > 0) {
              this.SectionTitle('语法元素', 'Syntax')
              Column() {
                ForEach(this.detail.tokens, (tok: PldbStatTile) => {
                  this.TokenRow(tok)
                }, (tok: PldbStatTile) => `${tok.en}_${tok.value}`)
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.colors().surface2)
              .borderRadius(12)
            }

            if (this.detail.funFact !== '') {
              this.SectionTitle('趣闻', 'Fun Fact')
              Row({ space: 10 }) {
                Text('💡').fontSize(18)
                Text(this.detail.funFact)
                  .fontSize(14).fontColor(this.colors().amber).lineHeight(21)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .padding(12)
              .backgroundColor(this.colors().amberBg)
              .borderRadius(12)
            }

            if (this.detail.links.length > 0) {
              this.SectionTitle('相关链接', 'Links')
              Column() {
                ForEach(this.detail.links, (link: PldbLinkItem) => {
                  this.LinkRow(link)
                }, (link: PldbLinkItem) => `${link.en}_${link.url}`)
              }
              .width('100%')
              .padding({ left: 12, right: 12 })
              .backgroundColor(this.colors().surface2)
              .borderRadius(12)
            }

            if (this.detail.goodreads.length > 0) {
              this.SectionTitle('推荐书目', 'Goodreads')
              Column() {
                ForEach(this.detail.goodreads, (row: PldbBookRow) => {
                  this.BookRow(row)
                }, (row: PldbBookRow, idx: number) => `${row.title}_${idx}`)
              }
              .width('100%')
            }

            if (this.detail.papers.length > 0) {
              this.SectionTitle('代表论文', 'Papers')
              Column() {
                ForEach(this.detail.papers, (row: PldbBookRow) => {
                  this.BookRow(row)
                }, (row: PldbBookRow, idx: number) => `${row.title}_${idx}`)
              }
              .width('100%')
            }

            if (this.detail.isbndb.length > 0) {
              this.SectionTitle('出版书籍', 'ISBNdb')
              Column() {
                ForEach(this.detail.isbndb, (row: PldbBookRow) => {
                  this.BookRow(row)
                }, (row: PldbBookRow, idx: number) => `${row.title}_${idx}`)
              }
              .width('100%')
            }

            if (this.detail.news.length > 0) {
              this.SectionTitle('社区讨论', 'Hacker News')
              Column() {
                ForEach(this.detail.news, (row: PldbNewsRow) => {
                  this.NewsRow(row)
                }, (row: PldbNewsRow, idx: number) => `${row.title}_${idx}`)
              }
              .width('100%')
            }

            Column({ space: 6 }) {
              Text(this.t('数据来源：PLDB', 'Source: PLDB') + ' · pldb.com')
                .fontSize(12.5).fontColor(this.colors().text3)
              if (this.detail.measurements > 0) {
                Text(this.t('已收录 ', 'Measured ') + `${this.detail.measurements}`
                  + this.t(' 项度量数据', ' metrics'))
                  .fontSize(12.5).fontColor(this.colors().text3)
              }
            }
            .alignItems(HorizontalAlign.Start).width('100%')
            .margin({ top: 24 })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.topInset, bottom: this.safeBottom + 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((ctx: NavDestinationContext) => {
      // 路由参数为条目 id（列表卡片与关系 chip 都传 string）
      const p = ctx.pathInfo.param as string;
      if (typeof p === 'string' && p !== '') {
        this.targetId = p;
      }
      this.loadDetail();
      this.loadFavState();
      // 最近浏览埋点：每次进入页面记录一次（语言切换不重复记录）
      UserStore.instance.recordView(FavKind.PLDB, this.targetId).catch(() => {});
    })
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text('‹').fontSize(28).fontColor(this.colors().text1)
      }
      .width(38).height(38).borderRadius(10)
      .onClick(() => { this.pathStack.pop(); })

      Text(this.detail.name === '' ? this.targetId : this.detail.name)
        .fontSize(17).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent).fontFamily('monospace')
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

  @Builder
  TitleBlock() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.detail.name)
          .fontSize(30).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1).fontFamily('monospace')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.detail.rank > 0) {
          Text(`#${this.detail.rank}`)
            .fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().accent).fontFamily('monospace')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(10)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Flex({ wrap: FlexWrap.Wrap }) {
        Text(pldbTagLabel(this.detail.tag, this.lang))
          .fontSize(11).fontColor(this.colors().text2)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(6)
          .border({ width: 1, color: this.colors().border })
          .margin({ right: 8, bottom: 8 })

        if (this.detail.appeared > 0) {
          Text(`${this.detail.appeared}`)
            .fontSize(11).fontColor(this.colors().text2).fontFamily('monospace')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().surface2)
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
        }

        if (this.detail.isOpenSource) {
          Text(this.t('开源', 'Open Source'))
            .fontSize(11).fontColor('#16A34A')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(Ui.a('#16A34A', this.isDark ? 0.16 : 0.10))
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
        }

        if (this.detail.aka !== '') {
          Text(this.t('别名：', 'aka: ') + this.detail.aka)
            .fontSize(11).fontColor(this.colors().text3)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().surface2)
            .borderRadius(6)
            .maxLines(1)
            .margin({ right: 8, bottom: 8 })
        }
      }
      .width('100%')

      Column({ space: 6 }) {
        if (this.detail.creators !== '') {
          this.InfoRow('创建者', 'Creator', this.detail.creators)
        }
        if (this.detail.lab !== '') {
          this.InfoRow('机构', 'Lab', this.detail.lab)
        }
        if (this.detail.country !== '') {
          this.InfoRow('国家/地区', 'Country', this.detail.country)
        }
        if (this.detail.latestVersion !== '') {
          this.InfoRow('最新版本', 'Version', this.detail.latestVersion)
        }
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .width('100%')
    .margin({ top: 12 })
  }

  @Builder
  InfoRow(zhLabel: string, enLabel: string, value: string) {
    Row() {
      Text(this.t(zhLabel, enLabel))
        .fontSize(13).fontColor(this.colors().text3).width(84)
      Text(value)
        .fontSize(14).fontColor(this.colors().text1)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%').padding({ top: 5, bottom: 5 })
  }

  @Builder
  SectionTitle(zh: string, en: string) {
    Text(this.t(zh, en))
      .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      .width('100%')
      .margin({ top: 24, bottom: 12 })
  }

  @Builder
  StatTile(tile: PldbStatTile) {
    Column({ space: 4 }) {
      Text(tile.value)
        .fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
      Text(this.t(tile.zh, tile.en))
        .fontSize(11).fontColor(this.colors().text3)
    }
    .alignItems(HorizontalAlign.Center)
    .constraintSize({ minWidth: 100 })
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(this.colors().surface)
    .borderRadius(14)
    .border({ width: 1, color: this.colors().border })
    .margin({ right: 10, bottom: 10 })
  }

  @Builder
  TokenRow(tok: PldbStatTile) {
    Row({ space: 10 }) {
      Text(this.t(tok.zh, tok.en))
        .fontSize(13).fontColor(this.colors().text3).width(96)
      Text(tok.value)
        .fontSize(13.5).fontColor(this.colors().text1).fontFamily('monospace')
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Stack() {
        this.CopyGlyph(this.colors().accent)
      }
      .width(28).height(28).borderRadius(8)
      .backgroundColor(this.colors().surface)
      .onClick(() => { this.copyText(tok.value); })
    }
    .width('100%').padding({ top: 7, bottom: 7 })
    .border({ width: { bottom: 1 }, color: this.colors().border })
  }

  @Builder
  RelationBlock(group: PldbRelationGroup) {
    Column({ space: 8 }) {
      Text(this.t(group.zh, group.en))
        .fontSize(13).fontColor(this.colors().text3).width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(group.ids, (rid: string) => {
          Text(this.relName(rid))
            .fontSize(13).fontColor(this.colors().accent).fontFamily('monospace')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .margin({ right: 8, bottom: 8 })
            .onClick(() => { this.openRelation(rid); })
        }, (rid: string) => rid)
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  LinkRow(link: PldbLinkItem) {
    Row({ space: 10 }) {
      Text(this.t(link.zh, link.en))
        .fontSize(13).fontColor(this.colors().text2).width(96)
      Text(link.url)
        .fontSize(12.5).fontColor(this.colors().accent).fontFamily('monospace')
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('↗')
        .fontSize(15).fontColor(this.colors().text3)
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .border({ width: { bottom: 1 }, color: this.colors().border })
    .onClick(() => { this.openUrl(link.url); })
  }

  @Builder
  BookRow(row: PldbBookRow) {
    Column({ space: 3 }) {
      Text(row.title)
        .fontSize(14).fontColor(this.colors().text1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text(row.meta)
        .fontSize(12).fontColor(this.colors().text3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start).width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: this.colors().border })
  }

  @Builder
  NewsRow(row: PldbNewsRow) {
    Column({ space: 3 }) {
      Text(row.title)
        .fontSize(14)
        .fontColor(row.url === '' ? this.colors().text1 : this.colors().accent)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text(row.meta)
        .fontSize(12).fontColor(this.colors().text3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start).width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: this.colors().border })
    .onClick(() => { this.openUrl(row.url); })
  }

  @Builder
  CopyGlyph(color: string) {
    Stack() {
      Row()
        .width(11).height(11).borderRadius(2.5)
        .border({ width: 1.2, color: color })
        .offset({ x: -3, y: -3 })
      Row()
        .width(11).height(11).borderRadius(2.5)
        .border({ width: 1.2, color: color })
        .offset({ x: 3, y: 3 })
    }
    .width(20).height(20)
  }

  @Builder
  TermBlock(header: string, code: string) {
    Column() {
      Row({ space: 6 }) {
        Row().width(10).height(10).borderRadius(5).backgroundColor('#FF5F56')
        Row().width(10).height(10).borderRadius(5).backgroundColor('#FFBD2E')
        Row().width(10).height(10).borderRadius(5).backgroundColor('#27C93F')
        Text(header).fontSize(12).fontColor('#8B949E').fontFamily('monospace').margin({ left: 6 })
        Blank()
        Stack() {
          this.CopyGlyph('#AEB6C2')
        }
        .width(28).height(28).borderRadius(8)
        .onClick(() => { this.copyText(code); })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor('#161B22')

      Text(code)
        .width('100%').padding(14)
        .fontSize(13).fontColor('#D6DBE2').fontFamily('monospace')
        .backgroundColor('#0D1117')
        .textAlign(TextAlign.Start)
    }
    .width('100%').borderRadius(12).clip(true)
  }
}
