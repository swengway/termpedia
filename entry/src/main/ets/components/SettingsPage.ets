import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Env } from '../common/Env';
import { Haptic } from '../common/Haptic';
import { AppContext } from '../common/AppContext';
import { Effects } from '../common/Effects';
import { Logger } from '../common/Logger';
import { DbExporter, ExportFormat, ExportLang } from '../data/DbExporter';
import { uiMaterial } from '@kit.ArkUI';

const REPO_URL: string = 'https://gitee.com/xuangui-swengway/linux-command-for-harmony';

@Component
struct SettingSwitchRow {
  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop isOn: boolean = false;
  @Prop rowEnabled: boolean = true;
  onToggle: (v: boolean) => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lightSense') lightSense: boolean = true;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private material(): uiMaterial.Material {
    return this.lightSense ? Effects.immersive() : uiMaterial.Material.empty;
  }

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
        Text(this.desc).fontSize(12).fontColor(this.tc().text3)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)

      if (Env.api26()) {
        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(this.rowEnabled ? this.tc().accent : this.tc().text3)
          .enabled(this.rowEnabled)
          .systemMaterial(this.material())
          .onChange((v: boolean) => { this.onToggle(v); })
      } else {
        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(this.rowEnabled ? this.tc().accent : this.tc().text3)
          .enabled(this.rowEnabled)
          .onChange((v: boolean) => { this.onToggle(v); })
      }
    }
    .width('100%').padding(16)
    .opacity(this.rowEnabled ? 1 : 0.45)
    .backgroundColor(this.tc().surface)
    .borderRadius(18)
    .border({ width: 1, color: this.tc().border })
  }
}

@Component
export struct SettingsPage {
  @StorageLink('isDark') isDark: boolean = false;
  @StorageLink('lang') lang: Lang = Lang.ZH;
  @StorageLink('followSystemTheme') @Watch('onFollowChanged') followTheme: boolean = true;
  @StorageLink('systemDark') @Watch('onSystemDarkChanged') systemDark: boolean = false;
  @StorageLink('lightSense') lightSense: boolean = true;
  @StorageLink('pressGlow') pressGlow: boolean = true;
  @StorageLink('vibrateOn') vibrateOn: boolean = true;
  @StorageProp('topInset') topInset: number = 0;
  @State private exporting: boolean = false;
  @State private showExportSheet: boolean = false;
  @State private selFmt: ExportFormat = ExportFormat.JSON;
  @State private selLang: ExportLang = ExportLang.ZH;
  // 数据库多选：命令库 / 百科库（PLDB），两者可同时勾选
  @State private selCmd: boolean = true;
  @State private selPldb: boolean = false;
  @State private showDataNotes: boolean = false;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private onFollowChanged(): void {
    if (this.followTheme) {
      this.isDark = this.systemDark;
    }
  }

  private onSystemDarkChanged(): void {
    if (this.followTheme) {
      this.isDark = this.systemDark;
    }
  }

  private toast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  // 打开 Gitee 仓库页面
  private openRepo(): void {
    Haptic.tap();
    const ctx = AppContext.get();
    if (ctx === null) {
      this.toast(this.t('暂时无法打开链接', 'Cannot open the link right now'));
      return;
    }
    ctx.openLink(REPO_URL).catch(() => {
      this.toast(this.t('无法打开链接', 'Cannot open the link'));
    });
  }

  // 导出数据库：打开胶囊选择面板，再选保存位置
  private openExportSheet(): void {
    if (this.exporting) {
      return;
    }
    Haptic.tap();
    this.selFmt = ExportFormat.JSON;
    this.selLang = this.lang === Lang.EN ? ExportLang.EN : ExportLang.ZH;
    this.selCmd = true;
    this.selPldb = false;
    this.showExportSheet = true;
  }

  // 查看日志：切换抽屉内容为日志表格页
  private openLogs(): void {
    Haptic.tap();
    AppStorage.setOrCreate('drawerView', 'logs');
  }

  private pickFmt(f: ExportFormat): void {
    if (this.selFmt === f) {
      return;
    }
    Haptic.tap();
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.selFmt = f;
    });
  }

  private pickLang(l: ExportLang): void {
    if (this.selLang === l) {
      return;
    }
    Haptic.tap();
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.selLang = l;
    });
  }

  private confirmExport(): void {
    if (this.exporting) {
      return;
    }
    if (!this.selCmd && !this.selPldb) {
      this.toast(this.t('请选择要导出的数据库', 'Select at least one database'));
      return;
    }
    Haptic.tap();
    this.showExportSheet = false;
    this.runExport();
  }

  private async runExport(): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    this.exporting = true;
    try {
      const results = await DbExporter.exportDatabases(
        ctx, this.selCmd, this.selPldb, this.selLang, this.selFmt);
      if (results !== null && results.length > 0) {
        let bytes = 0;
        let cmdCount = -1;
        let pldbCount = -1;
        for (let i = 0; i < results.length; i++) {
          bytes += results[i].bytes;
          if (results[i].database === 'commands' && cmdCount < 0) {
            cmdCount = results[i].count;
          }
          if (results[i].database === 'pldb' && pldbCount < 0) {
            pldbCount = results[i].count;
          }
        }
        const parts: string[] = [];
        if (cmdCount >= 0) {
          parts.push(this.t(`命令 ${cmdCount} 条`, `${cmdCount} commands`));
        }
        if (pldbCount >= 0) {
          parts.push(this.t(`百科 ${pldbCount} 条`, `${pldbCount} encyclopedia entries`));
        }
        const joined: string = parts.join(this.t('、', ', '));
        this.toast(this.t(
          `已导出 ${results.length} 份文件（${joined}，共 ${this.fmtSize(bytes)}）`,
          `Exported ${results.length} files (${joined}, ${this.fmtSize(bytes)} total)`));
        Logger.info('Export',
          `数据导出成功：${results.length} 份文件，共 ${this.fmtSize(bytes)}`,
          `Export finished: ${results.length} files, ${this.fmtSize(bytes)} total`);
      }
    } catch (err) {
      this.toast(this.t('导出失败，请重试', 'Export failed, please retry'));
      Logger.error('Export',
        '数据导出失败或被取消',
        'Export failed or cancelled');
    }
    this.exporting = false;
  }

  private previewText(): string {
    if (!this.selCmd && !this.selPldb) {
      return this.t('请选择要导出的数据库', 'Select at least one database');
    }
    const ext: string = this.selFmt === ExportFormat.JSON ? 'json'
      : (this.selFmt === ExportFormat.MD ? 'md' : 'sql');
    const langTargets: ExportLang[] = this.selLang === ExportLang.ZH ? [ExportLang.ZH]
      : (this.selLang === ExportLang.EN ? [ExportLang.EN] : [ExportLang.EN, ExportLang.ZH]);
    const names: string[] = [];
    if (this.selCmd) {
      for (const l of langTargets) {
        names.push(`termpedia-commands-${l === ExportLang.ZH ? 'zh' : 'en'}.${ext}`);
      }
    }
    if (this.selPldb) {
      for (const l of langTargets) {
        names.push(`termpedia-pldb-${l === ExportLang.ZH ? 'zh' : 'en'}.${ext}`);
      }
    }
    return names.join(' + ');
  }

  private fmtSize(n: number): string {
    if (n < 1024) {
      return `${n} B`;
    }
    if (n < 1024 * 1024) {
      return `${(n / 1024).toFixed(1)} KB`;
    }
    return `${(n / 1024 / 1024).toFixed(1)} MB`;
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(this.t('设置', 'Settings'))
          .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
          .width('100%').padding({ top: 14 })

        // 外观
        Column({ space: 10 }) {
          Text(this.t('外观', 'Appearance'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          SettingSwitchRow({
            title: this.t('跟随系统', 'Follow system'),
            desc: this.t('自动跟随系统的深浅色模式', 'Match the system light / dark mode'),
            isOn: this.followTheme,
            onToggle: (v: boolean) => {
              Haptic.tap();
              this.followTheme = v;
              if (v) {
                this.isDark = this.systemDark;
              }
            }
          })
          SettingSwitchRow({
            title: this.t('深色模式', 'Dark mode'),
            desc: this.followTheme
              ? this.t('已跟随系统，关闭“跟随系统”后可手动切换',
                'Following system. Turn off Follow system to switch manually.')
              : this.t('切换亮色 / 暗色主题', 'Switch light / dark theme'),
            isOn: this.isDark,
            rowEnabled: !this.followTheme,
            onToggle: (v: boolean) => {
              Haptic.tap();
              if (!this.followTheme) {
                this.isDark = v;
              }
            }
          })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 效果与反馈
        Column({ space: 10 }) {
          Text(this.t('效果与反馈', 'Effects & feedback'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          SettingSwitchRow({
            title: this.t('沉浸光感', 'Immersive material'),
            desc: this.t('光感反馈、交互形变、反色自适应全开', 'Light feedback, interactive deformation & color invert'),
            isOn: this.lightSense,
            onToggle: (v: boolean) => { Haptic.tap(); this.lightSense = v; }
          })
          SettingSwitchRow({
            title: this.t('按压光效', 'Press glow'),
            desc: this.t('按压卡片时柔和发光反馈', 'Soft glow when pressing cards'),
            isOn: this.pressGlow,
            onToggle: (v: boolean) => { Haptic.tap(); this.pressGlow = v; }
          })
          SettingSwitchRow({
            title: this.t('震动反馈', 'Haptic feedback'),
            desc: this.t('轻触操作时短促震动', 'Short vibration on touch actions'),
            isOn: this.vibrateOn,
            onToggle: (v: boolean) => { Haptic.tap(); this.vibrateOn = v; }
          })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 语言
        Column({ space: 10 }) {
          Text(this.t('语言', 'Language'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          Row() {
            Column({ space: 2 }) {
              Text(this.t('界面语言', 'Interface language'))
                .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
              Text(this.t('命令名保持英文原文', 'Command names stay original'))
                .fontSize(12).fontColor(this.tc().text3)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)

            Row({ space: 2 }) {
              this.LangChip(Lang.ZH, '中')
              this.LangChip(Lang.EN, 'EN')
            }
            .padding(3)
            .backgroundColor(this.tc().surface2)
            .borderRadius(999)
            .border({ width: 1, color: this.tc().border })
          }
          .width('100%').padding(16)
          .backgroundColor(this.tc().surface)
          .borderRadius(18)
          .border({ width: 1, color: this.tc().border })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 关于
        Column({ space: 10 }) {
          Text(this.t('关于', 'About'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Text(this.t('应用', 'App')).fontSize(14).fontColor(this.tc().text3)
              Text(this.t('令典 Termpedia', 'Termpedia'))
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)
            Row({ space: 12 }) {
              Text(this.t('数据来源', 'Data source')).fontSize(14).fontColor(this.tc().text3)
              Text(this.t(
                'linux-command · LinuxCommandLibrary · PLDB（Programming Language DataBase）',
                'linux-command · LinuxCommandLibrary · PLDB (Programming Language DataBase)'))
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)
            Row({ space: 12 }) {
              Text(this.t('运行方式', 'Mode')).fontSize(14).fontColor(this.tc().text3)
              Text(this.t('全离线', 'Fully offline'))
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)

            Divider()
              .strokeWidth(1)
              .color(this.tc().border)
              .width('100%')

            // 开源仓库：点击跳转 Gitee
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(this.t('开源仓库', 'Open-source repo'))
                  .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
                Text(this.t('开源的 HarmonyOS Linux 命令百科，欢迎 Star、Issue 与共建',
                  'Open-source HarmonyOS Linux command encyclopedia. Stars and PRs welcome'))
                  .fontSize(12).fontColor(this.tc().text3)
                Text(REPO_URL)
                  .fontSize(11.5).fontColor(this.tc().accent)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.arrow_up_right'))
                .fontSize(17).fontColor([this.tc().text3])
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.openRepo(); })

            // 导出数据库：JSON / Markdown / SQL
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(this.t('导出数据库', 'Export database'))
                  .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
                Text(this.t('命令库与百科库均可导出为 JSON / Markdown / SQL',
                  'Export commands & encyclopedia as JSON / Markdown / SQL'))
                  .fontSize(12).fontColor(this.tc().text3)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.exporting) {
                LoadingProgress().width(20).height(20).color(this.tc().accent)
              } else {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(15).fontColor([this.tc().text3])
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .opacity(this.exporting ? 0.55 : 1)
            .onClick(() => { this.openExportSheet(); })
            .bindSheet($$this.showExportSheet, this.exportSheetBody(), {
              height: SheetSize.FIT_CONTENT,
              dragBar: true,
              showClose: false
            })

            Divider()
              .strokeWidth(1)
              .color(this.tc().border)
              .width('100%')

            // 查看日志：结构化表格展示应用运行日志
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(this.t('查看日志', 'View logs'))
                  .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
                Text(this.t('表格化查看应用运行日志，快速滚动定位问题',
                  'Browse app logs as a table to locate issues'))
                  .fontSize(12).fontColor(this.tc().text3)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15).fontColor([this.tc().text3])
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.openLogs(); })

            Divider()
              .strokeWidth(1)
              .color(this.tc().border)
              .width('100%')

            // 数据说明：数据来源、时效性与准确性提醒
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(this.t('数据说明', 'Data notes'))
                  .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
                Text(this.t('数据来源与时效性说明，使用前请留意',
                  'About data sources & freshness. Please read before use'))
                  .fontSize(12).fontColor(this.tc().text3)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15).fontColor([this.tc().text3])
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              Haptic.tap();
              this.showDataNotes = true;
            })
            .bindSheet($$this.showDataNotes, this.dataNotesSheet(), {
              height: SheetSize.MEDIUM,
              dragBar: true,
              showClose: false
            })
          }
          .width('100%').padding(16)
          .backgroundColor(this.tc().surface)
          .borderRadius(18)
          .border({ width: 1, color: this.tc().border })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.topInset, bottom: 120 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('100%')
    .backgroundColor(this.tc().bg)
    .scrollBar(BarState.Off)
  }

  @Builder
  LangChip(l: Lang, label: string) {
    Text(label)
      .fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor(this.lang === l ? this.tc().accent : this.tc().text3)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(999)
      .backgroundColor(this.lang === l ? this.tc().surface : Color.Transparent)
      .onClick(() => { this.lang = l; })
  }

  // ===== 导出面板 =====

  @Builder
  exportSheetBody() {
    Column({ space: 18 }) {
      Column({ space: 4 }) {
        Text(this.t('导出数据库', 'Export database'))
          .fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
        Text(this.t('选择数据库、格式与语言，全离线导出', 'Pick database, format & language, fully offline'))
          .fontSize(12).fontColor(this.tc().text3)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 10 }) {
        Text(this.t('数据库', 'Database'))
          .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.tc().text3).width('100%')
        Row({ space: 4 }) {
          Text(this.t('命令库', 'Commands'))
            .fontSize(13.5).fontWeight(FontWeight.Medium)
            .fontColor(this.selCmd ? Color.White : this.tc().text2)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .padding({ top: 9, bottom: 9 })
            .borderRadius(999)
            .backgroundColor(this.selCmd ? this.tc().accent : Color.Transparent)
            .onClick(() => {
              Haptic.tap();
              this.selCmd = !this.selCmd;
            })
          Text(this.t('百科库', 'Encyclopedia'))
            .fontSize(13.5).fontWeight(FontWeight.Medium)
            .fontColor(this.selPldb ? Color.White : this.tc().text2)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .padding({ top: 9, bottom: 9 })
            .borderRadius(999)
            .backgroundColor(this.selPldb ? this.tc().accent : Color.Transparent)
            .onClick(() => {
              Haptic.tap();
              this.selPldb = !this.selPldb;
            })
        }
        .width('100%')
        .padding(4)
        .backgroundColor(this.tc().surface2)
        .borderRadius(999)
        .border({ width: 1, color: this.tc().border })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 10 }) {
        Text(this.t('格式', 'Format'))
          .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.tc().text3).width('100%')
        Row({ space: 4 }) {
          this.fmtChip(ExportFormat.JSON, 'JSON')
          this.fmtChip(ExportFormat.MD, 'Markdown')
          this.fmtChip(ExportFormat.SQL, 'SQL')
        }
        .width('100%')
        .padding(4)
        .backgroundColor(this.tc().surface2)
        .borderRadius(999)
        .border({ width: 1, color: this.tc().border })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 10 }) {
        Text(this.t('语言', 'Language'))
          .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.tc().text3).width('100%')
        Row({ space: 4 }) {
          this.expLangChip(ExportLang.ZH, this.t('中文', 'Chinese'))
          this.expLangChip(ExportLang.EN, 'English')
          this.expLangChip(ExportLang.BOTH, this.t('两份', 'Both'))
        }
        .width('100%')
        .padding(4)
        .backgroundColor(this.tc().surface2)
        .borderRadius(999)
        .border({ width: 1, color: this.tc().border })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Text(this.previewText())
        .fontSize(11.5).fontColor(this.tc().text3)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row({ space: 8 }) {
        if (this.exporting) {
          LoadingProgress().width(18).height(18).color(Color.White)
        }
        Text(this.exporting ? this.t('导出中…', 'Exporting…') : this.t('导出', 'Export'))
          .fontSize(15.5).fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .width('100%')
      .height(50)
      .justifyContent(FlexAlign.Center)
      .borderRadius(999)
      .backgroundColor(this.tc().accent)
      .opacity(this.exporting ? 0.7 : 1)
      .onClick(() => { this.confirmExport(); })
    }
    .width('100%')
    .padding({ left: 22, right: 22, top: 18, bottom: 30 })
    .backgroundColor(this.tc().surface)
  }

  @Builder
  fmtChip(f: ExportFormat, label: string) {
    Text(label)
      .fontSize(13.5).fontWeight(FontWeight.Medium)
      .fontColor(this.selFmt === f ? Color.White : this.tc().text2)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .padding({ top: 9, bottom: 9 })
      .borderRadius(999)
      .backgroundColor(this.selFmt === f ? this.tc().accent : Color.Transparent)
      .onClick(() => { this.pickFmt(f); })
  }

  @Builder
  expLangChip(l: ExportLang, label: string) {
    Text(label)
      .fontSize(13.5).fontWeight(FontWeight.Medium)
      .fontColor(this.selLang === l ? Color.White : this.tc().text2)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .padding({ top: 9, bottom: 9 })
      .borderRadius(999)
      .backgroundColor(this.selLang === l ? this.tc().accent : Color.Transparent)
      .onClick(() => { this.pickLang(l); })
  }

  // ===== 数据说明面板 =====

  @Builder
  notePara(title: string, body: string) {
    Column({ space: 4 }) {
      Text(title)
        .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
        .width('100%')
      Text(body)
        .fontSize(12.5).fontColor(this.tc().text3)
        .width('100%')
        .lineHeight(20)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  dataNotesSheet() {
    Column({ space: 14 }) {
      Column({ space: 4 }) {
        Text(this.t('数据说明', 'Data notes'))
          .fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
        Text(this.t('使用本应用数据前，请先了解以下内容', 'Please read the following before using the data'))
          .fontSize(12).fontColor(this.tc().text3)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Scroll() {
        Column({ space: 14 }) {
          this.notePara(
            this.t('数据来源', 'Data sources'),
            this.t(
              '命令库数据来自开源项目 linux-command 与 LinuxCommandLibrary；语言百科数据来自 PLDB（Programming Language DataBase）。两者均为公开的开源数据集，本应用以离线快照形式内置。',
              'Command data comes from the open-source projects linux-command and LinuxCommandLibrary; encyclopedia data comes from PLDB (a Programming Language DataBase). Both are public open datasets bundled as offline snapshots in this app.'))
          this.notePara(
            this.t('开源数据的局限', 'Limits of community data'),
            this.t(
              'PLDB 主要依靠半自动化程序抓取与社区人工提交维护，条目众多、链路较长，诞生年份、用户规模、外部链接等字段可能过时或存在偏差，请勿将其视为权威结论。',
              'PLDB is maintained by semi-automated crawlers and manual community submissions. With a long pipeline and thousands of entries, fields such as birth year, user counts and external links may be outdated or inaccurate. Do not treat them as authoritative.'))
          this.notePara(
            this.t('快照更新滞后', 'Snapshot lag'),
            this.t(
              '本应用内置的数据快照随应用版本更新。若应用版本未及时跟进上游数据库，上游最新的新增条目与修正可能尚未同步到应用内，也会表现为"旧数据"。',
              'The bundled data snapshot updates with each app release. If a release lags behind the upstream databases, the newest upstream additions and fixes may not be synced yet, which also appears as stale data.'))
          this.notePara(
            this.t('使用建议', 'Advice'),
            this.t(
              '如应用内信息与官方文档不一致，请以官方文档为准。欢迎通过开源仓库 Issue 反馈数据问题，帮助我们在后续版本中改进。',
              'When app data conflicts with official documentation, trust the official docs. Data issue reports via the open-source repo are welcome and help us improve future releases.'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 22, right: 22, top: 18, bottom: 24 })
    .backgroundColor(this.tc().surface)
  }
}
