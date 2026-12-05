import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';

@Component
export struct TimestampToolPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：内容滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;
  @State unitMs: boolean = false;        // 时间戳输入单位：false 秒 / true 毫秒
  @State tsInput: string = '';
  @State dateInput: string = '';
  @State nowMs: number = Date.now();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private pad(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  private formatDate(ms: number): string {
    const d = new Date(ms);
    return `${d.getFullYear()}-${this.pad(d.getMonth() + 1)}-${this.pad(d.getDate())} ` +
      `${this.pad(d.getHours())}:${this.pad(d.getMinutes())}:${this.pad(d.getSeconds())}`;
  }

  private tsToDate(): string {
    const raw = this.tsInput.trim();
    if (raw === '') {
      return '—';
    }
    const n = Number(raw);
    if (n !== n) {
      return this.t('无效时间戳', 'Invalid timestamp');
    }
    const ms = this.unitMs ? n : n * 1000;
    return this.formatDate(ms);
  }

  private dateToTs(): string {
    const raw = this.dateInput.trim();
    if (raw === '') {
      return '—';
    }
    const ms = new Date(raw.replace(' ', 'T')).getTime();
    if (ms !== ms) {
      return this.t('无效日期', 'Invalid date');
    }
    return `${Math.floor(ms / 1000)}`;
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          this.TopBar()
          this.NowCard()
          this.TsToDateCard()
          this.DateToTsCard()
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
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([this.colors().text1])
      }
      .width(40).height(40).borderRadius(12)
      .onClick(() => { this.pathStack.pop(); })

      Text(this.t('时间戳转换器', 'Timestamp converter'))
        .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        .layoutWeight(1).textAlign(TextAlign.Center)
      Stack() {}.width(40).height(40)
    }
    .width('100%')
    .margin({ top: 4, bottom: 2 })
  }

  @Builder
  NowCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.t('当前时间', 'Now')).fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.t('刷新', 'Refresh'))
          .fontSize(13).fontColor(this.colors().accent)
          .onClick(() => { Haptic.tap(); this.nowMs = Date.now(); })
      }.width('100%')

      Text(`${Math.floor(this.nowMs / 1000)}`)
        .fontSize(34).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
      Text(this.formatDate(this.nowMs))
        .fontSize(14).fontColor(this.colors().text2).fontFamily('monospace')
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
    .shadow({ radius: 16, color: Ui.a('#000000', this.isDark ? 0.45 : 0.06), offsetX: 0, offsetY: 6 })
  }

  @Builder
  TsToDateCard() {
    Column({ space: 12 }) {
      Text(this.t('时间戳 → 日期', 'Timestamp → Date'))
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().text1).width('100%')

      Row({ space: 8 }) {
        TextInput({ text: this.tsInput, placeholder: this.t('输入时间戳', 'Enter timestamp') })
          .layoutWeight(1).height(44)
          .fontColor(this.colors().text1).fontFamily('monospace')
          .backgroundColor(this.colors().surface2)
          .borderRadius(12)
          .placeholderColor(this.colors().text3)
          .onChange((v: string) => { this.tsInput = v; })

        Row({ space: 2 }) {
          this.UnitChip(false, 's')
          this.UnitChip(true, 'ms')
        }
        .padding(3)
        .backgroundColor(this.colors().surface2)
        .borderRadius(999)
        .border({ width: 1, color: this.colors().border })
      }.width('100%')

      Row() {
        Text(this.t('结果', 'Result')).fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.tsToDate())
          .fontSize(15).fontColor(this.colors().accent).fontFamily('monospace')
          .maxLines(2).textAlign(TextAlign.End)
      }.width('100%')
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  UnitChip(ms: boolean, label: string) {
    Text(label)
      .fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor(this.unitMs === ms ? this.colors().accent : this.colors().text3)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(999)
      .backgroundColor(this.unitMs === ms ? this.colors().surface : Color.Transparent)
      .onClick(() => { Haptic.tap(); this.unitMs = ms; })
  }

  @Builder
  DateToTsCard() {
    Column({ space: 12 }) {
      Text(this.t('日期 → 时间戳', 'Date → Timestamp'))
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().text1).width('100%')

      TextInput({ text: this.dateInput, placeholder: 'YYYY-MM-DD HH:mm:ss' })
        .width('100%').height(44)
        .fontColor(this.colors().text1).fontFamily('monospace')
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
        .placeholderColor(this.colors().text3)
        .onChange((v: string) => { this.dateInput = v; })

      Row() {
        Text(this.t('时间戳(秒)', 'Timestamp (s)')).fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.dateToTs())
          .fontSize(15).fontColor(this.colors().accent).fontFamily('monospace')
      }.width('100%')
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }
}
