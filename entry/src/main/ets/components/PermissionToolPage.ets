import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { pasteboard } from '@kit.BasicServicesKit';

interface PermPreset {
  a: number;
  b: number;
  c: number;
  zh: string;
  en: string;
}

@Component
export struct PermissionToolPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：内容滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @State bits: number[] = [6, 4, 4]; // 所有者/用户组/其他人，各 0~7

  private presets: PermPreset[] = [
    { a: 7, b: 5, c: 5, zh: '755 可执行文件', en: '755 Executable' },
    { a: 6, b: 4, c: 4, zh: '644 普通文件', en: '644 Regular file' },
    { a: 6, b: 0, c: 0, zh: '600 私有文件', en: '600 Private file' },
    { a: 7, b: 7, c: 7, zh: '777 完全开放', en: '777 Fully open' },
    { a: 7, b: 0, c: 0, zh: '700 仅本人', en: '700 Owner only' },
    { a: 6, b: 4, c: 0, zh: '640 组可读', en: '640 Group read' }
  ];

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private octal(): string {
    return `${this.bits[0]}${this.bits[1]}${this.bits[2]}`;
  }

  private symbolic(): string {
    let s: string = '';
    for (let i = 0; i < 3; i++) {
      const v = this.bits[i];
      s += (v & 4) !== 0 ? 'r' : '-';
      s += (v & 2) !== 0 ? 'w' : '-';
      s += (v & 1) !== 0 ? 'x' : '-';
    }
    return s;
  }

  private toggleBit(g: number, bit: number): void {
    Haptic.tap();
    const nb: number[] = this.bits.slice();
    nb[g] = nb[g] ^ bit;
    this.bits = nb;
  }

  private setPreset(p: PermPreset): void {
    Haptic.tap();
    this.bits = [p.a, p.b, p.c];
  }

  private async copyCmd(): Promise<void> {
    Haptic.tap();
    const cmd = `chmod ${this.octal()}`;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cmd);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: this.t(`已复制：${cmd}`, `Copied: ${cmd}`)
      });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: cmd });
    }
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          this.TopBar()
          this.ResultCard()
          this.MatrixCard()
          this.PresetCard()
          this.ExplainCard()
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

      Text(this.t('权限转换器', 'Permission converter'))
        .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        .layoutWeight(1).textAlign(TextAlign.Center)
      Stack() {}.width(40).height(40)
    }
    .width('100%')
    .margin({ top: 4, bottom: 2 })
  }

  @Builder
  ResultCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.t('数字模式', 'Octal')).fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.t('符号模式', 'Symbolic')).fontSize(13).fontColor(this.colors().text3)
      }.width('100%')

      Row() {
        Text(this.octal())
          .fontSize(40).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1).fontFamily('monospace')
        Blank()
        Text(this.symbolic())
          .fontSize(22).fontWeight(FontWeight.Medium)
          .fontColor(this.colors().accent).fontFamily('monospace')
      }.width('100%')

      Row({ space: 8 }) {
        Text('chmod').fontSize(14).fontColor(this.colors().text3).fontFamily('monospace')
        Text(this.octal())
          .fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1).fontFamily('monospace')
        Blank()
        Text(this.t('复制', 'Copy')).fontSize(13).fontColor(this.colors().accent)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(this.colors().surface2)
      .borderRadius(12)
      .border({ width: 1, color: this.colors().border })
      .onClick(() => { this.copyCmd(); })
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
    .shadow({ radius: 16, color: Ui.a('#000000', this.isDark ? 0.45 : 0.06), offsetX: 0, offsetY: 6 })
  }

  @Builder
  MatrixCard() {
    Column({ space: 6 }) {
      Row() {
        Text('').width(84)
        Text(this.t('读 (r)', 'Read (r)')).fontSize(12).fontColor(this.colors().text3).layoutWeight(1).textAlign(TextAlign.Center)
        Text(this.t('写 (w)', 'Write (w)')).fontSize(12).fontColor(this.colors().text3).layoutWeight(1).textAlign(TextAlign.Center)
        Text(this.t('执行 (x)', 'Exec (x)')).fontSize(12).fontColor(this.colors().text3).layoutWeight(1).textAlign(TextAlign.Center)
      }.width('100%').padding({ bottom: 4 })

      this.GroupRow(this.t('所有者', 'Owner'), 0)
      this.GroupRow(this.t('用户组', 'Group'), 1)
      this.GroupRow(this.t('其他人', 'Others'), 2)
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  GroupRow(name: string, g: number) {
    Row() {
      Text(name).fontSize(14).fontColor(this.colors().text2).width(84)
      Column() { this.Cell(g, 4) }.layoutWeight(1).alignItems(HorizontalAlign.Center)
      Column() { this.Cell(g, 2) }.layoutWeight(1).alignItems(HorizontalAlign.Center)
      Column() { this.Cell(g, 1) }.layoutWeight(1).alignItems(HorizontalAlign.Center)
    }
    .width('100%').padding({ top: 8, bottom: 8 })
  }

  @Builder
  Cell(g: number, bit: number) {
    Stack() {
      if ((this.bits[g] & bit) !== 0) {
        Text('✓').fontSize(15).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
      }
    }
    .width(30).height(30).borderRadius(8)
    .backgroundColor((this.bits[g] & bit) !== 0 ? this.colors().accent : this.colors().surface2)
    .border({
      width: 1,
      color: (this.bits[g] & bit) !== 0 ? this.colors().accent : this.colors().border
    })
    .onClick(() => { this.toggleBit(g, bit); })
  }

  @Builder
  PresetCard() {
    Column({ space: 10 }) {
      Text(this.t('常用权限', 'Common permissions'))
        .fontSize(13).fontColor(this.colors().text3).width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.presets, (p: PermPreset) => {
          Text(this.lang === Lang.ZH ? p.zh : p.en)
            .fontSize(13).fontColor(this.colors().text2).fontFamily('monospace')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(this.colors().surface)
            .borderRadius(999)
            .border({ width: 1, color: this.colors().border })
            .margin({ right: 8, bottom: 8 })
            .onClick(() => { this.setPreset(p); })
        }, (p: PermPreset) => `${p.a}${p.b}${p.c}`)
      }.width('100%')
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  ExplainCard() {
    Column({ space: 8 }) {
      Text(this.t('权限说明', 'About permissions'))
        .fontSize(13).fontColor(this.colors().text3).width('100%')
      Text(this.t(
        'r 读 = 4，w 写 = 2，x 执行 = 1。每组三位相加：如 7 = rwx，6 = rw-，5 = r-x。',
        'r read = 4, w write = 2, x execute = 1. Sum per group: 7 = rwx, 6 = rw-, 5 = r-x.'))
        .fontSize(13).fontColor(this.colors().text2).lineHeight(21).width('100%')
      Text(this.t(
        '三位数字依次表示 所有者 / 用户组 / 其他人。',
        'The three digits mean Owner / Group / Others.'))
        .fontSize(13).fontColor(this.colors().text2).lineHeight(21).width('100%')
    }
    .width('100%').padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }
}
