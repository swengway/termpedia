import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { PathStore, PathEntry, PathGroup, PathType, PathDistro, DangerLevel, PathIntent, PathCat } from '../data/PathData';
import { pasteboard } from '@kit.BasicServicesKit';

const DANGER_RED: string = '#DC2626';
const VIRTUAL_PURPLE: string = '#7C3AED';
const DEV_GREEN: string = '#059669';

@Component
export struct PathToolPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：列表/筛选面板底部操作区预留
  @StorageProp('safeBottom') safeBottom: number = 28;
  @State private query: string = '';
  @State private intent: string = '';
  @State private cat: string = '';
  @State private groups: PathGroup[] = [];
  @State private total: number = 0;
  @State private showTop: boolean = false;
  @State private showFilter: boolean = false;
  @State private draftCat: string = '';
  @State private draftIntent: string = '';
  @State private draftCount: number = 0;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.total = PathStore.count();
    this.recompute();
  }

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private recompute(): void {
    this.groups = PathStore.filter(this.query, this.intent, this.cat);
  }

  private applyFilter(): void {
    this.recompute();
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private hasFilter(): boolean {
    return this.query.trim() !== '' || this.intent !== '' || this.cat !== '';
  }

  private async copy(text: string): Promise<void> {
    Haptic.tap();
    if (text === '') {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: this.t('已复制', 'Copied')
      });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: text });
    }
  }

  private matchCount(): number {
    let n = 0;
    for (let i = 0; i < this.groups.length; i++) {
      n += this.groups[i].entries.length;
    }
    return n;
  }

  private countFor(cat: string, intent: string): number {
    const gs = PathStore.filter(this.query, intent, cat);
    let n = 0;
    for (let i = 0; i < gs.length; i++) {
      n += gs[i].entries.length;
    }
    return n;
  }

  private catLabel(key: string): string {
    for (let i = 0; i < PathStore.cats.length; i++) {
      if (PathStore.cats[i].key === key) {
        return this.lang === Lang.ZH ? PathStore.cats[i].sZh : PathStore.cats[i].sEn;
      }
    }
    return key;
  }

  private intentLabel(key: string): string {
    for (let i = 0; i < PathStore.intents.length; i++) {
      if (PathStore.intents[i].key === key) {
        return this.lang === Lang.ZH ? PathStore.intents[i].zh : PathStore.intents[i].en;
      }
    }
    return key;
  }

  private openFilter(): void {
    Haptic.tap();
    this.draftCat = this.cat;
    this.draftIntent = this.intent;
    this.draftCount = this.countFor(this.draftCat, this.draftIntent);
    this.showFilter = true;
  }

  private pickCat(key: string): void {
    Haptic.tap();
    this.draftCat = this.draftCat === key ? '' : key;
    this.draftCount = this.countFor(this.draftCat, this.draftIntent);
  }

  private pickIntent(key: string): void {
    Haptic.tap();
    this.draftIntent = this.draftIntent === key ? '' : key;
    this.draftCount = this.countFor(this.draftCat, this.draftIntent);
  }

  private resetDraft(): void {
    Haptic.tap();
    this.draftCat = '';
    this.draftIntent = '';
    this.draftCount = this.countFor('', '');
  }

  private confirmFilter(): void {
    Haptic.tap();
    this.cat = this.draftCat;
    this.intent = this.draftIntent;
    this.showFilter = false;
    this.applyFilter();
  }

  private removeCat(): void {
    Haptic.tap();
    this.cat = '';
    this.applyFilter();
  }

  private removeIntent(): void {
    Haptic.tap();
    this.intent = '';
    this.applyFilter();
  }

  private typeLabel(t: PathType): string {
    if (t === PathType.DIR) {
      return this.t('目录', 'dir');
    }
    if (t === PathType.VIRTUAL) {
      return this.t('虚拟', 'virtual');
    }
    if (t === PathType.DEV) {
      return this.t('设备', 'device');
    }
    return this.t('文件', 'file');
  }

  private typeFg(t: PathType): string {
    if (t === PathType.DIR) {
      return this.colors().accent;
    }
    if (t === PathType.VIRTUAL) {
      return VIRTUAL_PURPLE;
    }
    if (t === PathType.DEV) {
      return DEV_GREEN;
    }
    return this.colors().text3;
  }

  private typeBg(t: PathType): string {
    if (t === PathType.DIR) {
      return this.colors().accentSoft;
    }
    if (t === PathType.VIRTUAL) {
      return Ui.a(VIRTUAL_PURPLE, this.isDark ? 0.22 : 0.10);
    }
    if (t === PathType.DEV) {
      return Ui.a(DEV_GREEN, this.isDark ? 0.22 : 0.10);
    }
    return this.colors().surface2;
  }

  private distroLabel(d: PathDistro): string {
    if (d === PathDistro.DEBIAN) {
      return 'Debian/Ubuntu';
    }
    if (d === PathDistro.RHEL) {
      return 'RHEL/CentOS';
    }
    return '';
  }

  private purpose(e: PathEntry): string {
    return this.lang === Lang.ZH ? e.zh : e.en;
  }

  private catName(g: PathGroup): string {
    return this.lang === Lang.ZH ? g.cat.zh : g.cat.en;
  }

  private groupKey(g: PathGroup): string {
    return `${g.cat.key}|${this.query}|${this.intent}|${this.cat}`;
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()
        this.SearchCard()

        Stack({ alignContent: Alignment.BottomEnd }) {
          Scroll(this.scroller) {
            Column({ space: 14 }) {
              if (this.cat === '' || this.cat === 'fhs') {
                this.FhsTip()
              }
              this.ResultList()
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 2, bottom: this.safeBottom + 16 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%').height('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.Top)
          .onDidScroll(() => {
            const y = this.scroller.currentOffset().yOffset;
            const show = y > 480;
            if (show !== this.showTop) {
              this.showTop = show;
            }
          })

          if (this.showTop) {
            this.TopFab()
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)
      .bindSheet($$this.showFilter, this.FilterSheet(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: true,
        showClose: false,
        backgroundColor: this.colors().surface
      })
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([this.colors().text1])
      }
      .width(40).height(40).borderRadius(12)
      .onClick(() => { this.pathStack.pop(); })

      Text(this.t('目录结构查询', 'Directory lookup'))
        .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        .layoutWeight(1).textAlign(TextAlign.Center)
      Stack() {}.width(40).height(40)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: this.topInset + 4, bottom: 2 })
  }

  @Builder
  SearchCard() {
    Column({ space: 10 }) {
      TextInput({ text: this.query, placeholder: this.t('搜索路径 / 用途 / 标签，如 nginx、日志、fstab', 'Search paths / purposes, e.g. nginx, logs, fstab') })
        .width('100%').height(44)
        .fontColor(this.colors().text1).fontSize(14)
        .fontFamily('monospace')
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
        .placeholderColor(this.colors().text3)
        .placeholderFont({ size: 13 })
        .onChange((v: string) => {
          this.query = v;
          this.applyFilter();
        })

      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(13)
            .fontColor([this.cat !== '' || this.intent !== '' ? Color.White : this.colors().text2])
          Text(this.t('筛选', 'Filter'))
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.cat !== '' || this.intent !== '' ? Color.White : this.colors().text2)
        }
        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
        .borderRadius(999)
        .backgroundColor(this.cat !== '' || this.intent !== '' ? this.colors().accent : this.colors().surface2)
        .border({
          width: 1,
          color: this.cat !== '' || this.intent !== '' ? this.colors().accent : this.colors().border
        })
        .onClick(() => { this.openFilter(); })

        if (this.cat !== '') {
          this.CatBadge()
        }
        if (this.intent !== '') {
          this.IntentBadge()
        }
        Blank()
        Text(this.hasFilter() ? `${this.matchCount()}/${this.total}` : this.t(`共 ${this.total} 条`, `${this.total} paths`))
          .fontSize(12).fontColor(this.colors().text3)
          .maxLines(1)
      }
      .width('100%')
    }
    .width('100%').padding(14)
    .backgroundColor(this.colors().surface)
    .borderRadius(16)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  CatBadge() {
    Row({ space: 4 }) {
      Text(this.catLabel(this.cat))
        .fontSize(11.5).fontColor(this.colors().accent).maxLines(1)
      SymbolGlyph($r('sys.symbol.xmark'))
        .fontSize(9).fontColor([this.colors().accent])
    }
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(999)
    .backgroundColor(this.colors().accentSoft)
    .border({ width: 1, color: Ui.a(this.colors().accent, this.isDark ? 0.45 : 0.30) })
    .onClick(() => { this.removeCat(); })
  }

  @Builder
  IntentBadge() {
    Row({ space: 4 }) {
      Text(this.intentLabel(this.intent))
        .fontSize(11.5).fontColor(this.colors().amber).maxLines(1)
      SymbolGlyph($r('sys.symbol.xmark'))
        .fontSize(9).fontColor([this.colors().amber])
    }
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(999)
    .backgroundColor(this.colors().amberBg)
    .border({ width: 1, color: Ui.a(this.colors().amber, this.isDark ? 0.45 : 0.30) })
    .onClick(() => { this.removeIntent(); })
  }

  @Builder
  FilterSheet() {
    Column() {
      Row() {
        Text(this.t('筛选', 'Filter'))
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 12, bottom: 4 })

      Scroll() {
        Column({ space: 18 }) {
          Column({ space: 10 }) {
            Text(this.t('分类', 'Category'))
              .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.colors().text3)
            Flex({ wrap: FlexWrap.Wrap }) {
              this.SheetCatChip('', this.t('全部', 'All'))
              ForEach(PathStore.cats, (c: PathCat) => {
                this.SheetCatChip(c.key, this.lang === Lang.ZH ? c.zh : c.en)
              }, (c: PathCat) => c.key)
            }
            .width('100%')
          }
          .width('100%').alignItems(HorizontalAlign.Start)

          Column({ space: 10 }) {
            Text(this.t('场景意图', 'Intent'))
              .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.colors().text3)
            Flex({ wrap: FlexWrap.Wrap }) {
              this.SheetIntentChip('', this.t('全部', 'All'))
              ForEach(PathStore.intents, (it: PathIntent) => {
                this.SheetIntentChip(it.key, this.lang === Lang.ZH ? it.zh : it.en)
              }, (it: PathIntent) => it.key)
            }
            .width('100%')
          }
          .width('100%').alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 12, bottom: 8 })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)

      Row({ space: 10 }) {
        Text(this.t('重置', 'Reset'))
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors().text2)
          .textAlign(TextAlign.Center)
          .height(44)
          .padding({ left: 22, right: 22 })
          .borderRadius(14)
          .backgroundColor(this.colors().surface2)
          .onClick(() => { this.resetDraft(); })

        Text(this.draftCount > 0 ? `${this.t('确定', 'Apply')} · ${this.draftCount}` : this.t('确定', 'Apply'))
          .fontSize(14).fontWeight(FontWeight.Bold).fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .height(44)
          .layoutWeight(1)
          .borderRadius(14)
          .backgroundColor(this.colors().accent)
          .onClick(() => { this.confirmFilter(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 10, bottom: this.safeBottom + 12 })
    }
    .width('100%').height('100%')
  }

  @Builder
  SheetCatChip(key: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.draftCat === key ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.draftCat === key ? Color.White : this.colors().text2)
      .padding({ left: 15, right: 15, top: 8, bottom: 8 })
      .borderRadius(999)
      .backgroundColor(this.draftCat === key ? this.colors().accent : this.colors().surface2)
      .border({ width: 1, color: this.draftCat === key ? this.colors().accent : this.colors().border })
      .margin({ right: 8, bottom: 10 })
      .onClick(() => { this.pickCat(key); })
  }

  @Builder
  SheetIntentChip(key: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.draftIntent === key ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.draftIntent === key ? Color.White : this.colors().text2)
      .padding({ left: 15, right: 15, top: 8, bottom: 8 })
      .borderRadius(999)
      .backgroundColor(this.draftIntent === key ? this.colors().accent : this.colors().surface2)
      .border({ width: 1, color: this.draftIntent === key ? this.colors().accent : this.colors().border })
      .margin({ right: 8, bottom: 10 })
      .onClick(() => { this.pickIntent(key); })
  }

  @Builder
  FhsTip() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.info_circle'))
        .fontSize(14).fontColor([this.colors().text3])
      Text(this.t(
        '现代发行版（RHEL 8+/Ubuntu 20+）中 /bin、/sbin、/lib 多是指向 /usr 对应目录的符号链接',
        'On modern distros (RHEL 8+/Ubuntu 20+) /bin, /sbin and /lib are symlinks into /usr'))
        .fontSize(11.5).fontColor(this.colors().text3)
        .layoutWeight(1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(Ui.a(this.colors().accent, this.isDark ? 0.10 : 0.05))
    .borderRadius(12)
  }

  @Builder
  TopFab() {
    Column() {
      SymbolGlyph($r('sys.symbol.chevron_up'))
        .fontSize(20).fontColor([this.colors().text1])
    }
    .width(46).height(46).borderRadius(23)
    .backgroundColor(this.colors().surface)
    .border({ width: 1, color: this.colors().border })
    .shadow({
      radius: 18,
      color: Ui.a('#000000', this.isDark ? 0.50 : 0.15),
      offsetX: 0, offsetY: 6
    })
    .margin({ right: 18, bottom: this.safeBottom + 12 })
    .onClick(() => {
      Haptic.tap();
      this.scroller.scrollTo({
        xOffset: 0, yOffset: 0,
        animation: { duration: 300, curve: Curve.EaseOut }
      });
    })
  }

  @Builder
  ResultList() {
    if (this.groups.length === 0) {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(28).fontColor([this.colors().text3])
        Text(this.t('没有匹配的路径，换个关键词或筛选条件试试', 'No matches, try another keyword or filter'))
          .fontSize(13).fontColor(this.colors().text3)
      }
      .width('100%')
      .padding({ top: 48, bottom: 48 })
      .alignItems(HorizontalAlign.Center)
    } else {
      ForEach(this.groups, (g: PathGroup) => {
        Column({ space: 10 }) {
          if (this.cat === '') {
            this.GroupHeader(g)
          }
          ForEach(g.entries, (e: PathEntry) => {
            this.PathCard(e)
          }, (e: PathEntry) => e.path)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }, (g: PathGroup) => this.groupKey(g))
    }
  }

  @Builder
  GroupHeader(g: PathGroup) {
    Row() {
      Text(this.catName(g))
        .fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      Blank()
      Text(`${g.entries.length}`)
        .fontSize(12).fontColor(this.colors().text3)
        .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        .borderRadius(999)
        .backgroundColor(this.colors().surface2)
    }
    .width('100%')
    .padding({ left: 2, right: 2 })
  }

  @Builder
  PathCard(e: PathEntry) {
    Column({ space: 9 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(e.path)
            .fontSize(14.5).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().text1).fontFamily('monospace')
          Text(this.purpose(e))
            .fontSize(12.5).fontColor(this.colors().text3)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 5 }) {
          Text(this.typeLabel(e.type))
            .fontSize(10).fontWeight(FontWeight.Medium)
            .fontColor(this.typeFg(e.type))
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(999)
            .backgroundColor(this.typeBg(e.type))
          if (e.distro !== PathDistro.BOTH) {
            Text(this.distroLabel(e.distro))
              .fontSize(10).fontWeight(FontWeight.Medium)
              .fontColor(this.colors().text3)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(999)
              .backgroundColor(this.colors().surface2)
          }
          if (e.danger === DangerLevel.HIGH) {
            Text(this.t('高危', 'HIGH'))
              .fontSize(10).fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(999)
              .backgroundColor(DANGER_RED)
          } else if (e.danger === DangerLevel.CAUTION) {
            Text(this.t('注意', 'CARE'))
              .fontSize(10).fontWeight(FontWeight.Bold)
              .fontColor(this.colors().amber)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(999)
              .backgroundColor(this.colors().amberBg)
          }
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (e.cmd !== '') {
        Row({ space: 8 }) {
          Text('❯')
            .fontSize(13).fontColor(this.colors().accent).fontFamily('monospace')
          Text(e.cmd)
            .fontSize(12.5).fontColor(this.colors().accent).fontFamily('monospace')
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(15).fontColor([this.colors().text3])
            .onClick(() => { this.copy(e.cmd); })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .backgroundColor(this.colors().surface2)
        .borderRadius(10)
      }

      if (e.danger === DangerLevel.HIGH) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
            .fontSize(13).fontColor([DANGER_RED])
          Text(this.t(
            '高危：改错可能导致无法登录或无法开机，操作前务必备份',
            'High risk: mistakes can break login or booting. Back up before editing'))
            .fontSize(11.5).fontColor(DANGER_RED)
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.colors().surface)
    .borderRadius(16)
    .border({
      width: 1,
      color: e.danger === DangerLevel.HIGH
        ? Ui.a(DANGER_RED, this.isDark ? 0.55 : 0.35)
        : this.colors().border
    })
    .onClick(() => { this.copy(e.path); })
  }
}
