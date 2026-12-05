import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { SpringProperty, SpringPropCategory } from '../model/Spring';
import { SpringRepository } from '../data/SpringRepository';
import { HiText } from './HiText';
import { highlightTerms } from '../common/Tokenizer';
import { pasteboard } from '@kit.BasicServicesKit';

/**
 * Spring Boot 应用属性速查（NavDestination 'SpringProps'）。
 *
 * 数据源 spring_property：应用属性页 19 个「名称/描述/默认值」大表逐行拆分
 * （~2000 项，构建期完成）。默认视图按分类浏览（GROUP BY category），
 * 输入关键词后切换为搜索结果（LIKE：名称前缀 > 名称包含 > 描述/分类包含）。
 * 点按行复制属性名（如 spring.datasource.url）。
 */
@Component
export struct SpringPropsPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State keyword: string = '';
  @State categories: SpringPropCategory[] = [];
  @State totalProps: number = 0;
  @State activeCategory: string = '';    // '' = 分类总览
  @State props: SpringProperty[] = [];
  @State loading: boolean = true;
  @State searching: boolean = false;
  @State pressedName: string = '';

  private searchTimer: number = -1;
  private requestSeq: number = 0;
  private scroller: Scroller = new Scroller();

  private colors() {
    return Ui.colors(this.isDark);
  }

  private t(zh: string, en: string): string {
    return Ui.t(this.lang, zh, en);
  }

  aboutToAppear(): void {
    this.loadCategories();
  }

  private onLangChanged(): void {
    this.loadCategories();
  }

  private async loadCategories(): Promise<void> {
    this.loading = true;
    this.keyword = '';
    this.activeCategory = '';
    this.props = [];
    try {
      this.categories = await SpringRepository.instance.listPropCategories(this.lang);
      this.totalProps = await SpringRepository.instance.countProps(this.lang);
    } catch (err) {
      this.categories = [];
      this.totalProps = 0;
    }
    this.loading = false;
  }

  // 关键词（小写）；空串 = 未在搜索
  private kw(): string {
    return this.keyword.trim().toLowerCase();
  }

  private scheduleSearch(): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => {
      this.runSearch();
    }, 200);
  }

  private async runSearch(): Promise<void> {
    const kw: string = this.kw();
    const seq: number = ++this.requestSeq;
    if (kw === '') {
      this.props = [];
      this.searching = false;
      return;
    }
    this.searching = true;
    try {
      const result: SpringProperty[] =
        await SpringRepository.instance.searchProperties(kw, this.lang, 100);
      if (seq !== this.requestSeq) {
        return; // 过期响应：用户已继续输入，丢弃
      }
      this.props = result;
    } catch (err) {
      if (seq === this.requestSeq) {
        this.props = [];
      }
    }
    if (seq === this.requestSeq) {
      this.searching = false;
      this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    }
  }

  // 分类点按：展开该分类全部属性（Actuator 最大 420 行，直接平铺）
  private async openCategory(category: string): Promise<void> {
    Haptic.tap();
    this.activeCategory = category;
    this.keyword = '';
    this.props = [];
    try {
      this.props = await SpringRepository.instance.listPropsByCategory(category, this.lang);
    } catch (err) {
      this.props = [];
    }
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private closeCategory(): void {
    Haptic.tap();
    this.activeCategory = '';
    this.props = [];
  }

  private rowPressed(name: string): boolean {
    return this.pressedName === name && this.pressGlow;
  }

  private terms(): string[] {
    return highlightTerms(this.keyword.trim());
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private async copyName(name: string): Promise<void> {
    Haptic.tap();
    if (name === '') {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, name);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast(this.t('已复制', 'Copied'));
    } catch (err) {
      this.toast(name);
    }
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()
        this.SearchBox()
        if (this.loading) {
          Column({ space: 12 }) {
            LoadingProgress().width(38).height(38).color(this.colors().accent)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.kw() !== '') {
          this.ResultList()
        } else if (this.activeCategory !== '') {
          this.CategoryList()
        } else {
          this.CategoryOverview()
        }
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset })
      .backgroundColor(this.colors().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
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

      Text(this.t('应用属性速查', 'Application Properties'))
        .fontSize(15.5).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent)
        .layoutWeight(1).textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Text(`${this.totalProps}`)
        .fontSize(13).fontColor(this.colors().text3)
        .fontFamily('monospace')
        .padding({ left: 6 })
    }
    .width('100%').height(56)
    .padding({ left: 8, right: 14 })
  }

  @Builder
  SearchBox() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(17).fontColor([this.colors().text3])
      TextInput({
        placeholder: this.t('搜索属性名，如 datasource…', 'Search properties, e.g. datasource…'),
        text: this.keyword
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
          this.keyword = v;
          this.scheduleSearch();
        })
      if (this.keyword !== '') {
        Text(this.t('清除', 'Clear'))
          .fontSize(12.5).fontColor(this.colors().accent)
          .onClick(() => {
            this.keyword = '';
            this.runSearch();
          })
      }
    }
    .width('100%')
    .padding({ left: Ui.padPage, right: Ui.padPage })
    .margin({ bottom: Ui.gapM })
  }

  // 分类总览：19 个分类 chips（名称 + 条数），点按展开该分类
  @Builder
  CategoryOverview() {
    Scroll(this.scroller) {
      Column() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.categories, (cat: SpringPropCategory) => {
            Row({ space: 7 }) {
              Text(cat.category)
                .fontSize(13)
                .fontColor(this.colors().text1)
                .maxLines(1)
              Text(`${cat.itemCount}`)
                .fontSize(11.5)
                .fontColor(this.colors().text3)
                .fontFamily('monospace')
            }
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .backgroundColor(this.colors().surface)
            .borderRadius(Ui.rBlock)
            .border({ width: 1, color: this.colors().border })
            .margin({ right: Ui.gapS, bottom: Ui.gapS })
            .onClick(() => {
              this.openCategory(cat.category);
            })
          }, (cat: SpringPropCategory) => `${cat.category}_${cat.itemCount}_${this.lang}`)
        }
        .width('100%')

        Text(this.t('点按分类浏览，或输入关键词搜索属性名', 'Tap a category or type to search property names'))
          .fontSize(11.5).fontColor(this.colors().text3)
          .width('100%')
          .margin({ top: Ui.gapM })

        Row().width('100%').height(this.safeBottom + 16)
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

  // 分类详情：返回 chips + 该分类属性列表
  @Builder
  CategoryList() {
    Column() {
      Scroll() {
        Row({ space: 8 }) {
          Text('‹')
            .fontSize(15).fontColor(this.colors().accent)
          Text(this.activeCategory)
            .fontSize(12.5).fontColor(this.colors().accent)
            .maxLines(1)
          Text(`${this.props.length}`)
            .fontSize(11.5).fontColor(this.colors().text3)
            .fontFamily('monospace')
        }
        .padding({ left: Ui.padPage, right: Ui.padPage })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .margin({ bottom: Ui.gapS })
      .onClick(() => { this.closeCategory(); })

      Scroll(this.scroller) {
        Column() {
          this.PropList()
          Row().width('100%').height(this.safeBottom + 16)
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
    .width('100%')
    .layoutWeight(1)
  }

  // 搜索结果列表（含搜索中/无结果态）
  @Builder
  ResultList() {
    Scroll(this.scroller) {
      Column() {
        if (this.searching && this.props.length === 0) {
          Column({ space: 12 }) {
            LoadingProgress().width(34).height(34).color(this.colors().accent)
          }
          .width('100%')
          .padding({ top: 60 })
        } else if (this.props.length === 0) {
          Text(this.t('没有匹配的属性', 'No matching properties'))
            .fontSize(13.5).fontColor(this.colors().text3)
            .padding({ top: 60 })
        } else {
          this.PropList()
        }
        Row().width('100%').height(this.safeBottom + 16)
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

  // 属性行列表：名称（mono，搜索时高亮）/ 描述 / 默认值，点按复制属性名
  @Builder
  PropList() {
    ForEach(this.props, (p: SpringProperty) => {
      Column({ space: 5 }) {
        if (this.kw() !== '') {
          HiText({
            text: p.name,
            terms: this.terms(),
            fontSize: 13.5,
            color: this.colors().accent,
            accent: this.colors().accent,
            weight: FontWeight.Bold,
            maxLines: 2,
            lineH: 19,
            family: 'monospace'
          })
            .width('100%')
        } else {
          Text(p.name)
            .fontSize(13.5).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().accent)
            .fontFamily('monospace')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (p.description !== '') {
          Text(p.description)
            .fontSize(12.5).lineHeight(18)
            .fontColor(this.colors().text2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (p.defaultValue !== '' || p.category !== '') {
          Row({ space: 8 }) {
            if (p.defaultValue !== '') {
              Text(p.defaultValue)
                .fontSize(11).fontColor(this.colors().text2)
                .fontFamily('monospace')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 220 })
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(this.colors().surface2)
                .borderRadius(6)
            }
            if (this.kw() === '' && p.category !== '') {
              Text(p.category)
                .fontSize(11).fontColor(this.colors().text3)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            } else {
              Blank()
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .backgroundColor(this.rowPressed(p.name)
        ? Ui.a(this.colors().accent, this.isDark ? 0.30 : 0.16)
        : this.colors().surface)
      .borderRadius(Ui.rCard)
      .border({
        width: 1,
        color: this.rowPressed(p.name)
          ? Ui.a(this.colors().accent, 0.5) : this.colors().border
      })
      .scale({
        x: this.pressedName === p.name ? 0.975 : 1,
        y: this.pressedName === p.name ? 0.975 : 1
      })
      .margin({ bottom: Ui.gapS })
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) {
          animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressedName = p.name; });
        } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
          animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressedName = ''; });
        }
      })
      .onClick(() => {
        this.copyName(p.name);
      })
    }, (p: SpringProperty) => `${p.name}_${this.kw()}_${this.lang}`)
  }
}
