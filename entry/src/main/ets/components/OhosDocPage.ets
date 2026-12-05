import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import {
  OhosDoc, OhosDocBody, OhosApi, OhosSection, OhosTable, OhosErrorCode,
  OhosParam, OhosReturn, OhosErrorRef, OhosExample, OhosCodeBlock,
  emptyOhosDoc, emptyOhosDocBody
} from '../model/Ohos';
import { OhosRepository } from '../data/OhosRepository';
import { UserStore, FavKind } from '../data/UserStore';
import { pasteboard } from '@kit.BasicServicesKit';

/**
 * OpenHarmony 文档详情（NavDestination 'OhosDoc'，参数 = 文档 id 或 "docId#方法名"）。
 *
 * 渲染层次：标题徽标区 → 导入语句（可复制）→ 简介 → 接口列表（名称/签名过滤 +
 * 单个展开参数/返回值/错误码/示例）→ 错误码 → 正文段落手风琴（表格/代码块）。
 * 正文取自 ohos_doc_body（构建期预变换，camelCase JSON），大文档默认折叠保证性能。
 * 搜索接口卡片跳转携带方法锚点：加载后接口列表自动过滤到目标方法并展开详情。
 * 顶栏下方悬浮章节索引（接口/错误码/段落）：onAreaChange 记录各区块在内容列内的
 * 布局位置，点按平滑滚动到对应区块，解决长文档「叠来叠去找不到位置」的问题。
 */
@Component
export struct OhosDocPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：正文滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State loaded: boolean = false;
  @State notFound: boolean = false;
  @State doc: OhosDoc = emptyOhosDoc();
  @State body: OhosDocBody = emptyOhosDocBody();
  @State apiFilter: string = '';
  @State filteredApis: OhosApi[] = [];
  @State expandedApiIdx: number = -1;
  @State expandedSectionIdx: number = -1;
  @State expandedErrorIdx: number = -1;
  @State isFav: boolean = false;
  // 详情页收藏变更后自增，驱动收藏页刷新
  @Consume('favVersion') favVersion: number = 0;

  private targetId: string = '';
  // 方法锚点：搜索接口卡片跳转参数形如 "docId#方法名"，加载后自动过滤并展开目标方法
  private anchorApi: string = '';
  private detailScroller: Scroller = new Scroller();
  // 章节索引锚点：各区块在内容列内的布局 Y（onAreaChange 记录，滚动不变）
  private anchorApisY: number = 0;
  private anchorErrorsY: number = 0;
  private anchorSectionsY: number = 0;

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
    this.isFav = await UserStore.instance.isFavorite(FavKind.OHOS, this.targetId);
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
        await UserStore.instance.addFavorite(FavKind.OHOS, this.targetId);
      } else {
        await UserStore.instance.removeFavorite(FavKind.OHOS, this.targetId);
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
      const doc: OhosDoc | null = await OhosRepository.instance.getDoc(this.targetId, this.lang);
      if (doc === null) {
        this.notFound = true;
      } else {
        this.doc = doc;
        this.notFound = false;
        const body: OhosDocBody | null =
          await OhosRepository.instance.getDocBody(this.targetId, this.lang);
        this.body = body !== null ? body : emptyOhosDocBody();
      }
    } catch (err) {
      this.notFound = true;
    }
    this.expandedApiIdx = -1;
    this.expandedSectionIdx = -1;
    this.expandedErrorIdx = -1;
    this.applyApiFilter();
    // 方法锚点定位：接口列表过滤到目标方法并展开第一项详情（消费一次，语言切换不再重复定位）
    if (this.anchorApi !== '') {
      this.apiFilter = this.anchorApi;
      this.applyApiFilter();
      if (this.filteredApis.length > 0) {
        this.expandedApiIdx = 0;
      }
      this.anchorApi = '';
    }
    this.loaded = true;
  }

  // 接口过滤：名称/签名/描述/所属类 匹配（大小写不敏感）
  private applyApiFilter(): void {
    const kw: string = this.apiFilter.trim().toLowerCase();
    if (kw === '') {
      this.filteredApis = this.body.apis;
      return;
    }
    const list: OhosApi[] = [];
    for (const api of this.body.apis) {
      if (api.name.toLowerCase().indexOf(kw) >= 0
        || api.signature.toLowerCase().indexOf(kw) >= 0
        || api.description.toLowerCase().indexOf(kw) >= 0
        || api.path.join('.').toLowerCase().indexOf(kw) >= 0) {
        list.push(api);
      }
    }
    this.filteredApis = list;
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

  // 章节索引条是否展示：正文至少有一个可跳转区块
  private hasBodyNav(): boolean {
    return this.body.apis.length > 0 || this.body.errorCodes.length > 0
      || this.body.sections.length > 0;
  }

  // 平滑滚动到内容列内的布局位置（onAreaChange 记录的锚点，滚动不影响其值）
  private jumpToSection(anchorY: number): void {
    Haptic.tap();
    this.detailScroller.scrollTo({
      xOffset: 0,
      yOffset: Math.max(0, anchorY - 6),
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  // Area.position.y 类型为 Length|undefined（number|string|Resource），锚点只认数字
  private lenToNum(v: Length | undefined): number {
    return typeof v === 'number' ? v : 0;
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()

        if (this.loaded && !this.notFound && this.hasBodyNav()) {
          this.IndexBar()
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

              if (this.doc.description !== '') {
                Text(this.doc.description)
                  .fontSize(14.5).fontColor(this.colors().text2).lineHeight(22)
                  .width('100%').margin({ top: 12 })
              }

              if (this.doc.importStmt !== '') {
                this.SectionTitle('导入模块', 'Import')
                this.TermBlock('import', this.doc.importStmt)
              }

              if (this.filteredApis.length > 0 || this.body.apis.length > 0) {
                Column() {
                  this.SectionTitle(`接口 (${this.body.apis.length})`, `APIs (${this.body.apis.length})`)
                  this.ApiFilterBox()
                  if (this.filteredApis.length === 0) {
                    Text(this.t('没有匹配的接口', 'No matching APIs'))
                      .fontSize(13).fontColor(this.colors().text3)
                      .padding({ top: 8, bottom: 8 })
                  }
                  Column() {
                    ForEach(this.filteredApis, (api: OhosApi, idx: number) => {
                      this.ApiItem(api, idx)
                    }, (api: OhosApi, idx: number) => `${api.name}_${idx}_${this.expandedApiIdx}_${this.lang}`)
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .onAreaChange((oldValue: Area, newValue: Area) => {
                  this.anchorApisY = this.lenToNum(newValue.position.y);
                })
              }

              if (this.body.errorCodes.length > 0) {
                Column() {
                  this.SectionTitle(`错误码 (${this.body.errorCodes.length})`, `Error Codes (${this.body.errorCodes.length})`)
                  Column() {
                    ForEach(this.body.errorCodes, (ec: OhosErrorCode, idx: number) => {
                      this.ErrorItem(ec, idx)
                    }, (ec: OhosErrorCode, idx: number) => `${ec.code}_${idx}_${this.expandedErrorIdx}`)
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .onAreaChange((oldValue: Area, newValue: Area) => {
                  this.anchorErrorsY = this.lenToNum(newValue.position.y);
                })
              }

              if (this.body.sections.length > 0) {
                Column() {
                  this.SectionTitle(`正文段落 (${this.body.sections.length})`, `Sections (${this.body.sections.length})`)
                  Column() {
                    ForEach(this.body.sections, (sec: OhosSection, idx: number) => {
                      this.SectionItem(sec, idx)
                    }, (sec: OhosSection, idx: number) => `${sec.heading}_${idx}_${this.expandedSectionIdx}`)
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .onAreaChange((oldValue: Area, newValue: Area) => {
                  this.anchorSectionsY = this.lenToNum(newValue.position.y);
                })
              }

              Column({ space: 4 }) {
                Text(this.t('数据来源：OpenHarmony 官方文档', 'Source: OpenHarmony docs'))
                  .fontSize(12.5).fontColor(this.colors().text3)
                Text(this.doc.id)
                  .fontSize(11.5).fontColor(this.colors().text3).fontFamily('monospace')
              }
              .alignItems(HorizontalAlign.Start).width('100%')
              .margin({ top: 24, bottom: 40 })
            }
          }
          .width('100%')
          .padding({ left: Ui.padPage, right: Ui.padPage, top: 10, bottom: this.safeBottom + 16 })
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
      // 路由参数：纯文档 id（列表卡片/搜索文档卡片），或 "docId#方法名"
      // （搜索接口卡片，'#' 后为方法名，加载后定位到目标方法）
      const p = ctx.pathInfo.param as string;
      if (typeof p === 'string' && p !== '') {
        const hashIdx: number = p.indexOf('#');
        if (hashIdx >= 0) {
          this.targetId = p.substring(0, hashIdx);
          this.anchorApi = p.substring(hashIdx + 1);
        } else {
          this.targetId = p;
          this.anchorApi = '';
        }
      }
      this.loadDetail();
      this.loadFavState();
      // 最近浏览埋点：每次进入页面记录一次（语言切换/锚点定位不重复记录）
      UserStore.instance.recordView(FavKind.OHOS, this.targetId).catch(() => {});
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

      Text(this.doc.title !== '' ? this.doc.title : this.targetId)
        .fontSize(15.5).fontWeight(FontWeight.Bold)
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

  // 悬浮章节索引条：概览 / 接口 / 错误码 / 正文段落，点按平滑跳转到对应区块
  @Builder
  IndexBar() {
    Scroll() {
      Row({ space: 8 }) {
        Text(this.t('概览', 'Overview'))
          .fontSize(12.5).fontColor(this.colors().text2)
          .padding({ left: 13, right: 13, top: 7, bottom: 7 })
          .backgroundColor(this.colors().surface)
          .borderRadius(999)
          .border({ width: 1, color: this.colors().border })
          .onClick(() => {
            this.jumpToSection(0);
          })
        if (this.body.apis.length > 0) {
          Text(this.t(`接口 ${this.body.apis.length}`, `APIs ${this.body.apis.length}`))
            .fontSize(12.5).fontColor(this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .onClick(() => {
              this.jumpToSection(this.anchorApisY);
            })
        }
        if (this.body.errorCodes.length > 0) {
          Text(this.t(`错误码 ${this.body.errorCodes.length}`, `Errors ${this.body.errorCodes.length}`))
            .fontSize(12.5).fontColor(this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .onClick(() => {
              this.jumpToSection(this.anchorErrorsY);
            })
        }
        if (this.body.sections.length > 0) {
          Text(this.t(`段落 ${this.body.sections.length}`, `Sections ${this.body.sections.length}`))
            .fontSize(12.5).fontColor(this.colors().text2)
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .onClick(() => {
              this.jumpToSection(this.anchorSectionsY);
            })
        }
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
      Text(this.doc.title)
        .fontSize(23).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        if (this.doc.kitDisplay !== '') {
          Text(this.doc.kitDisplay)
            .fontSize(11).fontColor(this.colors().accent)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(6)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              Haptic.tap();
              this.pathStack.pushPathByName('OhosKit', this.doc.kit);
            })
        }
        if (this.doc.category !== '') {
          this.Badge(this.doc.category, this.colors().text2, this.colors().surface2)
        }
        if (this.doc.fileType !== '') {
          this.Badge(this.doc.fileType, this.colors().text3, this.colors().surface2)
        }
        if (this.doc.isSystemApi) {
          this.Badge(this.t('系统接口', 'System API'), this.colors().amber, this.colors().amberBg)
        }
        if (this.doc.isDeprecated) {
          this.Badge(this.t('已废弃', 'Deprecated'), this.colors().amber, this.colors().amberBg)
        }
      }
      .width('100%')

      if (this.doc.subsystem !== '') {
        Row() {
          Text(this.t('子系统', 'Subsystem'))
            .fontSize(13).fontColor(this.colors().text3).width(84)
          Text(this.doc.subsystem)
            .fontSize(14).fontColor(this.colors().text1)
            .layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%').padding({ top: 5, bottom: 5 })
      }
    }
    .width('100%')
    .margin({ top: 12 })
  }

  @Builder
  Badge(label: string, colorVal: string, bgVal: string) {
    Text(label)
      .fontSize(11).fontColor(colorVal)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor(bgVal)
      .borderRadius(6)
      .margin({ right: 8, bottom: 8 })
  }

  @Builder
  SectionTitle(zh: string, en: string) {
    Row({ space: 8 }) {
      Row()
        .width(4).height(15).borderRadius(2)
        .backgroundColor(this.colors().accent)
      Text(this.t(zh, en))
        .fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1)
    }
    .width('100%')
    .margin({ top: 24, bottom: 12 })
  }

  @Builder
  ApiFilterBox() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(18).fontColor([this.colors().text3])
      TextInput({
        placeholder: this.t('过滤接口名称 / 签名…', 'Filter by name / signature…'),
        text: this.apiFilter
      })
        .layoutWeight(1)
        .height(40)
        .backgroundColor(this.colors().surface)
        .borderRadius(10)
        .placeholderColor(this.colors().text3)
        .fontColor(this.colors().text1)
        .fontSize(13.5)
        .padding({ left: 10, right: 10 })
        .onChange((v: string) => {
          this.apiFilter = v;
          this.applyApiFilter();
        })
      if (this.apiFilter !== '') {
        Text(this.t('清除', 'Clear'))
          .fontSize(12.5).fontColor(this.colors().accent)
          .onClick(() => {
            this.apiFilter = '';
            this.applyApiFilter();
          })
      }
    }
    .width('100%')
    .margin({ bottom: Ui.gapM })
  }

  @Builder
  ApiItem(api: OhosApi, idx: number) {
    Column({ space: 7 }) {
      Row({ space: 8 }) {
        Text(api.name)
          .fontSize(14.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent).fontFamily('monospace')
          .layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (api.version !== '') {
          Text(api.version)
            .fontSize(10.5).fontColor(this.colors().text2).fontFamily('monospace')
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.colors().surface2)
            .borderRadius(6)
        }
        if (api.deprecated === 1) {
          Text(this.t('废弃', 'Dep.'))
            .fontSize(10.5).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().amber)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.colors().amberBg)
            .borderRadius(6)
        }
        Text(this.expandedApiIdx === idx ? '▾' : '▸')
          .fontSize(13).fontColor(this.colors().text3)
      }.width('100%')

      if (api.signature !== '') {
        Text(api.signature)
          .fontSize(12.5).fontColor(this.colors().text2).fontFamily('monospace')
          .lineHeight(18)
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (api.description !== '') {
        Text(api.description)
          .fontSize(13).lineHeight(19)
          .fontColor(this.colors().text2)
          .maxLines(this.expandedApiIdx === idx ? 20 : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.expandedApiIdx === idx) {
        this.ApiDetail(api)
      }
    }
    .width('100%')
    .padding({ top: 11, bottom: 11, left: 14, right: 14 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rBlock)
    .border({ width: 1, color: this.colors().border })
    .margin({ bottom: 10 })
    .onClick(() => {
      Haptic.tap();
      this.expandedApiIdx = this.expandedApiIdx === idx ? -1 : idx;
    })
  }

  @Builder
  ApiDetail(api: OhosApi) {
    Column({ space: 10 }) {
      if (api.path.length > 0) {
        this.InfoLine(this.t('所属', 'In'), api.path.join('.'))
      }
      if (api.syscap !== '') {
        this.InfoLine(this.t('系统能力', 'SysCap'), api.syscap)
      }
      if (api.since !== '') {
        this.InfoLine(this.t('起始版本', 'Since'), api.since)
      }

      if (api.params.length > 0) {
        Text(this.t('参数', 'Params'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3)
          .width('100%')
        ForEach(api.params, (param: OhosParam) => {
          this.ApiParamRow(param)
        }, (param: OhosParam) => `${api.name}_${param.name}_${param.type}`)
      }

      if (api.returns.length > 0) {
        Text(this.t('返回值', 'Returns'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3)
          .width('100%')
        ForEach(api.returns, (ret: OhosReturn) => {
          Row({ space: 8 }) {
            Text(ret.type !== '' ? ret.type : 'void')
              .fontSize(12.5).fontColor(this.colors().accent).fontFamily('monospace')
              .constraintSize({ maxWidth: '45%' })
            Text(ret.description)
              .fontSize(12.5).fontColor(this.colors().text2)
              .layoutWeight(1)
          }
          .width('100%').padding({ top: 3, bottom: 3 })
          .alignItems(VerticalAlign.Top)
        }, (ret: OhosReturn) => `${api.name}_${ret.type}`)
      }

      if (api.errors.length > 0) {
        Text(this.t('错误码', 'Errors'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3)
          .width('100%')
        ForEach(api.errors, (err: OhosErrorRef) => {
          Row({ space: 8 }) {
            Text(err.code)
              .fontSize(12.5).fontColor(this.colors().amber).fontFamily('monospace')
            Text(err.message)
              .fontSize(12).lineHeight(17)
              .fontColor(this.colors().text2)
              .layoutWeight(1)
          }
          .width('100%').padding({ top: 3, bottom: 3 })
          .alignItems(VerticalAlign.Top)
        }, (err: OhosErrorRef) => `${api.name}_${err.code}`)
      }

      if (api.examples.length > 0) {
        Text(this.t('示例', 'Example'))
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3)
          .width('100%')
        ForEach(api.examples, (ex: OhosExample, exIdx: number) => {
          this.TermBlock(ex.lang !== '' ? ex.lang : 'ts', ex.code)
        }, (ex: OhosExample, exIdx: number) => `${api.name}_ex_${exIdx}`)
      }
    }
    .width('100%')
    .margin({ top: 4 })
  }

  @Builder
  ApiParamRow(param: OhosParam) {
    Row({ space: 8 }) {
      Text(param.name)
        .fontSize(12.5).fontColor(this.colors().accent).fontFamily('monospace')
        .constraintSize({ maxWidth: '32%' })
      Text(param.type)
        .fontSize(12).fontColor(this.colors().text2).fontFamily('monospace')
        .constraintSize({ maxWidth: '32%' })
      if (param.required !== '') {
        Text(param.required === '是' || param.required === 'Yes' ? '*' : '')
          .fontSize(12.5).fontColor(this.colors().text3)
      }
      Text(param.description)
        .fontSize(12).lineHeight(17)
        .fontColor(this.colors().text2)
        .layoutWeight(1)
    }
    .width('100%').padding({ top: 3, bottom: 3 })
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  InfoLine(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(12.5).fontColor(this.colors().text3).width(72)
      Text(value)
        .fontSize(12.5).fontColor(this.colors().text1).fontFamily('monospace')
        .layoutWeight(1)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
  }

  @Builder
  ErrorItem(ec: OhosErrorCode, idx: number) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(ec.code)
          .fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().amber).fontFamily('monospace')
        Text(ec.name)
          .fontSize(13.5).fontColor(this.colors().text1).fontFamily('monospace')
          .layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.expandedErrorIdx === idx ? '▾' : '▸')
          .fontSize(13).fontColor(this.colors().text3)
      }.width('100%')

      if (this.expandedErrorIdx === idx) {
        if (ec.description !== '') {
          this.InfoLine(this.t('说明', 'Desc'), ec.description)
        }
        if (ec.cause !== '') {
          this.InfoLine(this.t('原因', 'Cause'), ec.cause)
        }
        if (ec.solution !== '') {
          this.InfoLine(this.t('处理', 'Fix'), ec.solution)
        }
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10, left: 14, right: 14 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rBlock)
    .border({ width: 1, color: this.colors().border })
    .margin({ bottom: 8 })
    .onClick(() => {
      Haptic.tap();
      this.expandedErrorIdx = this.expandedErrorIdx === idx ? -1 : idx;
    })
  }

  @Builder
  SectionItem(sec: OhosSection, idx: number) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Row()
          .width(sec.level > 2 ? (sec.level - 2) * 12 : 0)
          .height(1)
        Text(sec.heading !== '' ? sec.heading : this.t('（无标题）', '(untitled)'))
          .fontSize(sec.level <= 2 ? 14 : 13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .layoutWeight(1)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (sec.version !== '') {
          Text(sec.version)
            .fontSize(10.5).fontColor(this.colors().text2).fontFamily('monospace')
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.colors().surface2)
            .borderRadius(6)
        }
        Text(this.expandedSectionIdx === idx ? '▾' : '▸')
          .fontSize(13).fontColor(this.colors().text3)
      }.width('100%')

      if (this.expandedSectionIdx === idx) {
        if (sec.text !== '') {
          Text(sec.text)
            .fontSize(13.5).lineHeight(21)
            .fontColor(this.colors().text2)
            .width('100%')
        }
        ForEach(sec.tables, (tbl: OhosTable, tblIdx: number) => {
          this.TableBlock(tbl, `${idx}_${tblIdx}`)
        }, (tbl: OhosTable, tblIdx: number) => `${idx}_${tblIdx}_${tbl.headers.length}_${tbl.rows.length}`)
        ForEach(sec.codeBlocks, (code: OhosCodeBlock, codeIdx: number) => {
          this.TermBlock(code.lang !== '' ? code.lang : 'ts', code.code)
        }, (code: OhosCodeBlock, codeIdx: number) => `${idx}_${codeIdx}_${code.lang}`)
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10, left: 14, right: 14 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rBlock)
    .border({ width: 1, color: this.colors().border })
    .margin({ bottom: 8 })
    .onClick(() => {
      Haptic.tap();
      this.expandedSectionIdx = this.expandedSectionIdx === idx ? -1 : idx;
    })
  }

  @Builder
  TableBlock(tbl: OhosTable, key: string) {
    Column({ space: 6 }) {
      if (tbl.label !== '') {
        Text(tbl.label)
          .fontSize(12.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text3)
          .width('100%')
      }
      Column() {
        ForEach(tbl.headers, (h: string, hIdx: number) => {
          Text(h)
            .fontSize(11).fontColor(this.colors().text3).fontFamily('monospace')
            .padding({ top: 3, bottom: 3 })
            .width('100%')
        }, (h: string, hIdx: number) => `${key}_h_${hIdx}`)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(this.colors().surface2)
      .borderRadius(8)

      ForEach(tbl.rows, (row: string[], rowIdx: number) => {
        Column() {
          ForEach(row, (cell: string, cellIdx: number) => {
            Text(cell !== '' ? cell : '-')
              .fontSize(12).lineHeight(17)
              .fontColor(cellIdx === 0 ? this.colors().text1 : this.colors().text2)
              .fontFamily(cellIdx === 0 ? 'monospace' : 'default')
              .padding({ top: 2, bottom: 2 })
              .width('100%')
          }, (cell: string, cellIdx: number) => `${key}_r${rowIdx}_c${cellIdx}_${cell.length}`)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(this.colors().surface2)
        .borderRadius(8)
        .margin({ top: 5 })
      }, (row: string[], rowIdx: number) => `${key}_r${rowIdx}_${row.length}`)
    }
    .width('100%')
    .margin({ top: 8 })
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
        .fontSize(12.5).fontColor('#D6DBE2').fontFamily('monospace')
        .backgroundColor('#0D1117')
        .textAlign(TextAlign.Start)
    }
    .width('100%').borderRadius(12).clip(true)
    .margin({ top: 6 })
  }
}
