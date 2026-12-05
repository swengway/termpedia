import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { Logger, AppLogEntry, AppLogLevel } from '../common/Logger';
import { pasteboard } from '@kit.BasicServicesKit';

// 表格行模型：entry 为原始记录，num 为全局行号（同 Excel 行号），key 供 LazyForEach 复用
class LogRowItem {
  entry: AppLogEntry = new AppLogEntry();
  num: number = 0;
  key: string = '';
}

// LazyForEach 数据源：长列表按需构建行，滚动不卡顿
class LogDataSource implements IDataSource {
  private items: LogRowItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): LogRowItem {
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

  setItems(items: LogRowItem[]): void {
    this.items = items;
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }
}

/**
 * 日志查看页：把结构化日志渲染成 Excel 风格表格。
 *
 * - 顶部表头固定（序号 / 时间 / 级别 / 标签 / 内容），表体垂直滚动，整表可横向滚动；
 * - 级别筛选（全部 / 信息 / 警告 / 错误），点击行查看完整详情并支持复制；
 * - 每 2 秒轮询日志文件，有新日志自动刷新并保持当前滚动位置（实时定位问题）；
 * - 底部展示文件占用（上限 10MB），支持一键清空。
 */
@Component
export struct LogViewerPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：表格与详情面板底部统一上抬
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State private fileBytes: number = 0;
  @State private levelFilter: number = -1; // -1 全部 / 0 信息 / 1 警告 / 2 错误
  @State private infoCount: number = 0;
  @State private warnCount: number = 0;
  @State private errorCount: number = 0;
  @State private rowCount: number = 0;
  @State private loading: boolean = true;
  @State private showDetail: boolean = false;
  @State private detailItem: LogRowItem = new LogRowItem();
  @State private jumpVisible: boolean = false;

  private dataSource: LogDataSource = new LogDataSource();
  private scroller: Scroller = new Scroller();
  private allEntries: AppLogEntry[] = [];
  private pollId: number = -1;
  private lastBytes: number = -1;
  private firstLoad: boolean = true;

  // 表格最多展示的最近记录条数
  private readonly loadCap: number = 2000;

  // 列宽（vp）：序号 / 时间 / 级别 / 标签 / 内容
  private colIdx: number = 52;
  private colTime: number = 126;
  private colLevel: number = 64;
  private colTag: number = 112;
  private colMsg: number = 402;

  aboutToAppear(): void {
    // 先渲染 loading 首帧，再解析日志文件，避免大文件解析阻塞界面
    setTimeout(() => {
      this.reload(1);
    }, 40);
    // 轮询日志文件大小：有新日志写入时自动刷新并保持滚动位置
    this.pollId = setInterval(() => {
      const bytes: number = Logger.byteSize();
      if (bytes !== this.lastBytes) {
        this.reload(0);
      }
    }, 2000);
  }

  aboutToDisappear(): void {
    if (this.pollId >= 0) {
      clearInterval(this.pollId);
      this.pollId = -1;
    }
  }

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private toast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private tableWidth(): number {
    return this.colIdx + this.colTime + this.colLevel + this.colTag + this.colMsg;
  }

  // ===== 数据加载 =====

  // mode: 0 保持滚动位置（轮询刷新） / 1 滚动到最新
  private reload(mode: number): void {
    this.allEntries = Logger.readRecent(this.loadCap);
    let info = 0;
    let warn = 0;
    let err = 0;
    for (let i = 0; i < this.allEntries.length; i++) {
      const lv: number = this.allEntries[i].level;
      if (lv === AppLogLevel.ERROR) {
        err++;
      } else if (lv === AppLogLevel.WARN) {
        warn++;
      } else {
        info++;
      }
    }
    this.infoCount = info;
    this.warnCount = warn;
    this.errorCount = err;
    this.rowCount = this.allEntries.length;
    this.fileBytes = Logger.byteSize();
    this.lastBytes = this.fileBytes;
    this.rebuildRows(mode);
    this.loading = false;
  }

  // 按当前筛选条件重建表格行
  private rebuildRows(mode: number): void {
    // 仅轮询刷新（mode 0）需要保持滚动位置；表格未挂载时 Scroller 未绑定 List，
    // currentOffset() 会返回 undefined，直接读取 yOffset 会崩溃
    let yKeep: number = 0;
    if (mode === 0 && !this.loading && this.rowCount > 0) {
      yKeep = this.scroller.currentOffset().yOffset;
    }
    const rows: LogRowItem[] = [];
    for (let i = 0; i < this.allEntries.length; i++) {
      const e: AppLogEntry = this.allEntries[i];
      if (this.levelFilter >= 0 && e.level !== this.levelFilter) {
        continue;
      }
      const it: LogRowItem = new LogRowItem();
      it.entry = e;
      it.num = i + 1;
      it.key = `${i}_${e.time}`;
      rows.push(it);
    }
    this.dataSource.setItems(rows);
    if (mode === 1) {
      setTimeout(() => {
        // 表格未挂载时 Scroller 未绑定 List，跳过滚动操作避免异常
        if (!this.loading && this.rowCount > 0) {
          this.scroller.scrollEdge(Edge.Bottom);
        }
        this.jumpVisible = false;
      }, 60);
    } else {
      setTimeout(() => {
        if (!this.loading && this.rowCount > 0) {
          this.scroller.scrollTo({ xOffset: 0, yOffset: yKeep, animation: false });
        }
      }, 60);
    }
  }

  private setFilter(lv: number): void {
    if (this.levelFilter === lv) {
      return;
    }
    Haptic.tap();
    this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
      this.levelFilter = lv;
    });
    this.rebuildRows(1);
  }

  private jumpToEnd(): void {
    Haptic.tap();
    this.scroller.scrollEdge(Edge.Bottom);
    this.jumpVisible = false;
  }

  // 返回上一级入口：日志页由关于页以抽屉覆盖打开，直接收起抽屉回到关于页
  private closeBack(): void {
    Haptic.tap();
    AppStorage.setOrCreate('drawerOpen', false);
  }

  private confirmClear(): void {
    Haptic.tap();
    this.getUIContext().showAlertDialog({
      message: this.t('确定清空全部日志记录吗？', 'Clear all log records?'),
      primaryButton: {
        value: this.t('取消', 'Cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: this.t('清空', 'Clear'),
        fontColor: '#EF4444',
        action: () => {
          Logger.clear();
          Logger.info('Logger', '日志已清空', 'Logs cleared');
          this.reload(1);
        }
      },
      alignment: DialogAlignment.Center
    });
  }

  private async copyDetail(): Promise<void> {
    Haptic.tap();
    const text: string =
      `[${this.fmtFullTime(this.detailItem.entry.time)}] ` +
      `[${this.levelLabel(this.detailItem.entry.level)}] ` +
      `[${this.detailItem.entry.tag}] ${this.entryText(this.detailItem.entry)}`;
    try {
      const data: pasteboard.PasteData =
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast(this.t('已复制日志内容', 'Log copied'));
    } catch (err) {
      this.toast(this.t('复制失败', 'Copy failed'));
    }
  }

  private openDetail(item: LogRowItem): void {
    Haptic.tap();
    this.detailItem = item;
    this.showDetail = true;
  }

  // ===== 格式化 =====

  private pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  private pad3(n: number): string {
    return n < 10 ? `00${n}` : (n < 100 ? `0${n}` : `${n}`);
  }

  private fmtTime(ms: number): string {
    const d: Date = new Date(ms);
    return `${this.pad2(d.getHours())}:${this.pad2(d.getMinutes())}:` +
      `${this.pad2(d.getSeconds())}.${this.pad3(d.getMilliseconds())}`;
  }

  private fmtFullTime(ms: number): string {
    const d: Date = new Date(ms);
    return `${d.getFullYear()}-${this.pad2(d.getMonth() + 1)}-${this.pad2(d.getDate())} ` +
      this.fmtTime(ms);
  }

  private fmtSize(n: number): string {
    if (n < 1024) {
      return `${n} B`;
    }
    if (n < 1024 * 1024) {
      return `${(n / 1024).toFixed(1)} KB`;
    }
    return `${(n / 1024 / 1024).toFixed(2)} MB`;
  }

  private levelLabel(lv: number): string {
    if (lv === AppLogLevel.ERROR) {
      return this.t('错误', 'Error');
    }
    if (lv === AppLogLevel.WARN) {
      return this.t('警告', 'Warn');
    }
    return this.t('信息', 'Info');
  }

  // 日志内容按界面当前语言展示：无对应语言时回退另一种语言，再回退旧格式 msg
  private entryText(e: AppLogEntry): string {
    if (this.lang === Lang.ZH) {
      if (e.zh !== '') {
        return e.zh;
      }
      return e.en !== '' ? e.en : e.msg;
    }
    if (e.en !== '') {
      return e.en;
    }
    return e.zh !== '' ? e.zh : e.msg;
  }

  private levelColor(lv: number): string {
    if (lv === AppLogLevel.ERROR) {
      return '#EF4444';
    }
    if (lv === AppLogLevel.WARN) {
      return '#F59E0B';
    }
    return this.tc().accent;
  }

  private levelBg(lv: number): string {
    return Ui.a(this.levelColor(lv), 0.14);
  }

  private chipColor(lv: number): string {
    if (lv === AppLogLevel.ERROR) {
      return '#EF4444';
    }
    if (lv === AppLogLevel.WARN) {
      return '#F59E0B';
    }
    return this.tc().accent;
  }

  // ===== UI =====

  @Builder
  TopBar() {
    Row() {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(20).fontColor([this.tc().text1])
      }
      .width(40).height(40).borderRadius(12)
      .onClick(() => { this.closeBack(); })

      Column({ space: 2 }) {
        Text(this.t('查看日志', 'View logs'))
          .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
        Text(this.t('结构化表格 · 滚动定位问题', 'Structured table · scroll to locate issues'))
          .fontSize(11).fontColor(this.tc().text3)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 2 })

      // 右侧预留抽屉悬浮关闭按钮的空间
      Stack() {}.width(44).height(40)
    }
    .width('100%')
    .padding({ left: 12, right: 10, top: this.topInset + 8, bottom: 6 })
  }

  @Builder
  Toolbar() {
    Column({ space: 10 }) {
      // 级别筛选
      Row({ space: 6 }) {
        this.LevelChip(-1)
        this.LevelChip(0)
        this.LevelChip(1)
        this.LevelChip(2)
      }
      .width('100%')

      Row({ space: 10 }) {
        Text(`${this.fmtSize(this.fileBytes)} / 10 MB`)
          .fontSize(11).fontColor(this.tc().text3).fontFamily('monospace')
          .layoutWeight(1)

        Row({ space: 5 }) {
          Text('●').fontSize(8).fontColor('#22C55E')
          Text(this.t('实时', 'Live')).fontSize(11).fontColor(this.tc().text3)
        }
        .alignItems(VerticalAlign.Center)

        Stack() {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(15).fontColor([this.tc().text2])
        }
        .width(30).height(30).borderRadius(10)
        .backgroundColor(this.tc().surface2)
        .onClick(() => {
          Haptic.tap();
          this.reload(1);
        })

        Stack() {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(15).fontColor([this.tc().text2])
        }
        .width(30).height(30).borderRadius(10)
        .backgroundColor(this.tc().surface2)
        .onClick(() => { this.confirmClear(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, bottom: 10 })
  }

  // 芯片文案：lv 为常量按值传递没有问题；计数字符串必须在 Builder 体内读取 @State，
  // 若作为 @Builder 按值参数传入，首次渲染后不会随状态变化刷新（ArkUI 已知行为）
  private chipLabel(lv: number): string {
    if (lv === AppLogLevel.ERROR) {
      return this.t(`错误 ${this.errorCount}`, `Error ${this.errorCount}`);
    }
    if (lv === AppLogLevel.WARN) {
      return this.t(`警告 ${this.warnCount}`, `Warn ${this.warnCount}`);
    }
    if (lv === AppLogLevel.INFO) {
      return this.t(`信息 ${this.infoCount}`, `Info ${this.infoCount}`);
    }
    return this.t(`全部 ${this.rowCount}`, `All ${this.rowCount}`);
  }

  @Builder
  LevelChip(lv: number) {
    Text(this.chipLabel(lv))
      .fontSize(11.5).fontWeight(FontWeight.Medium)
      .fontColor(this.levelFilter === lv ? Color.White
        : (lv < 0 ? this.tc().text2 : this.chipColor(lv)))
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .maxLines(1)
      .padding({ top: 7, bottom: 7 })
      .borderRadius(999)
      .backgroundColor(this.levelFilter === lv
        ? (lv < 0 ? this.tc().accent : this.chipColor(lv))
        : this.tc().surface2)
      .onClick(() => { this.setFilter(lv); })
  }

  @Builder
  HeaderRow() {
    Row() {
      Text('#')
        .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tc().text3)
        .width(this.colIdx).height('100%')
        .padding({ left: 6, right: 6 })
        .textAlign(TextAlign.End)
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.t('时间', 'Time'))
        .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tc().text3)
        .width(this.colTime).height('100%')
        .padding({ left: 8, right: 8 })
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.t('级别', 'Level'))
        .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tc().text3)
        .width(this.colLevel).height('100%')
        .padding({ left: 8, right: 8 })
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.t('标签', 'Tag'))
        .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tc().text3)
        .width(this.colTag).height('100%')
        .padding({ left: 8, right: 8 })
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.t('内容', 'Message'))
        .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tc().text3)
        .width(this.colMsg).height('100%')
        .padding({ left: 8, right: 8 })
    }
    .width('100%')
    .height(36)
    .backgroundColor(this.tc().surface2)
    .border({ width: { bottom: 1 }, color: this.tc().border })
  }

  @Builder
  LogRow(item: LogRowItem) {
    Row() {
      Text(`${item.num}`)
        .fontSize(11).fontColor(this.tc().text3).fontFamily('monospace')
        .width(this.colIdx).height('100%')
        .padding({ left: 6, right: 6 })
        .textAlign(TextAlign.End)
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.fmtTime(item.entry.time))
        .fontSize(11).fontColor(this.tc().text2).fontFamily('monospace')
        .width(this.colTime).height('100%')
        .padding({ left: 8, right: 8 })
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Row() {
        Text(this.levelLabel(item.entry.level))
          .fontSize(10).fontWeight(FontWeight.Medium)
          .fontColor(this.levelColor(item.entry.level))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor(this.levelBg(item.entry.level))
      }
      .width(this.colLevel).height('100%')
      .padding({ left: 6, right: 6 })
      .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(item.entry.tag)
        .fontSize(11).fontColor(this.tc().text2)
        .width(this.colTag).height('100%')
        .padding({ left: 8, right: 8 })
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .border({ width: { right: 0.5 }, color: this.tc().border })

      Text(this.entryText(item.entry))
        .fontSize(11)
        .fontColor(item.entry.level === AppLogLevel.ERROR
          ? this.levelColor(AppLogLevel.ERROR) : this.tc().text1)
        .width(this.colMsg).height('100%')
        .padding({ left: 8, right: 8 })
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(42)
    .backgroundColor(item.num % 2 === 0 ? this.tc().surface2 : Color.Transparent)
    .onClick(() => { this.openDetail(item); })
  }

  @Builder
  TableArea() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // 外层横向滚动：表头与表体一起左右滚；内层 List 只做垂直滚动，表头因此固定在顶部
      Scroll() {
        Column() {
          this.HeaderRow()
          List({ scroller: this.scroller }) {
            LazyForEach(this.dataSource, (item: LogRowItem) => {
              ListItem() {
                this.LogRow(item)
              }
            }, (item: LogRowItem) => item.key)
          }
          .width(this.tableWidth())
          .layoutWeight(1)
          .backgroundColor(this.tc().surface)
          .divider({
            strokeWidth: 0.5,
            color: this.tc().border,
            startMargin: 0,
            endMargin: 0
          })
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .cachedCount(8)
          .onScrollIndex((start: number, end: number) => {
            this.jumpVisible = end < this.dataSource.totalCount() - 2;
          })
        }
        .width(this.tableWidth())
        .height('100%')
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Start)
      .width('100%')
      .height('100%')

      if (this.jumpVisible) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.arrow_down_to_line'))
            .fontSize(13).fontColor([this.tc().accent])
          Text(this.t('最新', 'Latest'))
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.tc().accent)
        }
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(999)
        .backgroundColor(this.tc().surface)
        .border({ width: 1, color: this.tc().border })
        .shadow({
          radius: 12,
          color: Ui.a('#000000', this.isDark ? 0.4 : 0.12),
          offsetX: 0, offsetY: 4
        })
        .margin({ right: 16, bottom: 18 })
        .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))
        .onClick(() => { this.jumpToEnd(); })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  LoadingView() {
    Column({ space: 12 }) {
      LoadingProgress().width(32).height(32).color(this.tc().accent)
      Text(this.t('正在读取日志…', 'Loading logs…'))
        .fontSize(12.5).fontColor(this.tc().text3)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  EmptyState() {
    Column({ space: 12 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(30).fontColor([this.tc().text3])
      }
      .width(64).height(64).borderRadius(20)
      .backgroundColor(this.tc().surface2)

      Text(this.t('暂无日志', 'No logs yet'))
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text2)
      Text(this.t('应用运行时会自动记录日志，新日志将实时显示在这里',
        'New logs will show up here in real time'))
        .fontSize(12).fontColor(this.tc().text3)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  DetailSheet() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Text(this.levelLabel(this.detailItem.entry.level))
          .fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.levelColor(this.detailItem.entry.level))
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(8)
          .backgroundColor(this.levelBg(this.detailItem.entry.level))

        Text(this.detailItem.entry.tag)
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
          .layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(`#${this.detailItem.num}`)
          .fontSize(12).fontColor(this.tc().text3).fontFamily('monospace')
      }
      .width('100%')

      Column({ space: 6 }) {
        Text(this.t('时间', 'Time'))
          .fontSize(11.5).fontColor(this.tc().text3).width('100%')
        Text(this.fmtFullTime(this.detailItem.entry.time))
          .fontSize(13.5).fontColor(this.tc().text1).fontFamily('monospace').width('100%')

        Text(this.t('内容', 'Message'))
          .fontSize(11.5).fontColor(this.tc().text3).width('100%')
          .margin({ top: 6 })
        Text(this.entryText(this.detailItem.entry))
          .fontSize(13.5).fontColor(this.tc().text1)
          .width('100%')
          .wordBreak(WordBreak.BREAK_ALL)
          .lineHeight(20)
          .copyOption(CopyOptions.InApp)
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.tc().surface2)
      .borderRadius(14)
      .alignItems(HorizontalAlign.Start)

      Row() {
        Blank()
        Text(this.t('复制该条日志', 'Copy this log'))
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor(Color.White)
          .padding({ left: 18, right: 18, top: 10, bottom: 10 })
          .borderRadius(999)
          .backgroundColor(this.tc().accent)
          .onClick(() => { this.copyDetail(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 22, right: 22, top: 18, bottom: 24 + this.safeBottom })
    .backgroundColor(this.tc().surface)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      this.TopBar()
      this.Toolbar()
      if (this.loading) {
        this.LoadingView()
      } else if (this.rowCount === 0) {
        this.EmptyState()
      } else {
        this.TableArea()
      }
    }
    .width('100%').height('100%')
    .backgroundColor(this.tc().bg)
    .padding({ bottom: this.safeBottom })
    .bindSheet($$this.showDetail, this.DetailSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false
    })
  }
}
