import { bundleManager } from '@kit.AbilityKit';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Haptic } from '../common/Haptic';
import { AppContext } from '../common/AppContext';
import { Logger } from '../common/Logger';
import { DbExporter, ExportDb, ExportFormat, ExportLang } from '../data/DbExporter';

const REPO_URL: string = 'https://gitee.com/xuangui-swengway/linux-command-for-harmony';

/**
 * 关于页（NavDestination 'About'）。
 *
 * 原设置页「关于」区块整体迁入：应用信息（含版本号）、开源仓库、
 * 导出数据库（半模态面板）、查看日志（抽屉日志页）、数据说明（半模态面板）。
 * 设置页仅保留一个入口按钮。
 */
@Component
export struct AboutPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('safeBottom') safeBottom: number = 28;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  @State private versionName: string = '';
  @State private exporting: boolean = false;
  @State private showExportSheet: boolean = false;
  @State private selFmt: ExportFormat = ExportFormat.JSON;
  @State private selLang: ExportLang = ExportLang.ZH;
  // 数据库多选（顺序同 ExportDb）：命令 / 百科 / OHOS 文档 / FastAPI / Spring / Spring 属性
  @State private selDbs: boolean[] = [true, false, false, false, false, false];
  @State private showDataNotes: boolean = false;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  aboutToAppear(): void {
    this.versionName = this.readVersion();
  }

  // 应用版本号（读不到时留空）
  private readVersion(): string {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return typeof info.versionName === 'string' ? info.versionName : '';
    } catch (err) {
      return '';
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

  // 查看日志：打开抽屉并切换为日志表格页（抽屉覆盖在本页之上）
  private openLogs(): void {
    Haptic.tap();
    AppStorage.setOrCreate('drawerView', 'logs');
    AppStorage.setOrCreate('drawerOpen', true);
  }

  // 导出数据库：打开胶囊选择面板，再选保存位置
  private openExportSheet(): void {
    if (this.exporting) {
      return;
    }
    Haptic.tap();
    this.selFmt = ExportFormat.JSON;
    this.selLang = this.lang === Lang.EN ? ExportLang.EN : ExportLang.ZH;
    this.selDbs = [true, false, false, false, false, false];
    this.showExportSheet = true;
  }

  private toggleDb(index: number): void {
    Haptic.tap();
    this.selDbs[index] = !this.selDbs[index];
  }

  // 当前勾选的数据库（顺序同 ExportDb 枚举）
  private selectedDbs(): ExportDb[] {
    const out: ExportDb[] = [];
    if (this.selDbs[0]) {
      out.push(ExportDb.COMMANDS);
    }
    if (this.selDbs[1]) {
      out.push(ExportDb.PLDB);
    }
    if (this.selDbs[2]) {
      out.push(ExportDb.OHOS);
    }
    if (this.selDbs[3]) {
      out.push(ExportDb.FASTAPI);
    }
    if (this.selDbs[4]) {
      out.push(ExportDb.SPRING);
    }
    if (this.selDbs[5]) {
      out.push(ExportDb.SPRING_PROPS);
    }
    return out;
  }

  private dbTitle(index: number): string {
    if (index === 0) {
      return this.t('命令库', 'Commands');
    }
    if (index === 1) {
      return this.t('百科库', 'Encyclopedia');
    }
    if (index === 2) {
      return this.t('OpenHarmony 文档', 'OpenHarmony docs');
    }
    if (index === 3) {
      return this.t('FastAPI 文档', 'FastAPI docs');
    }
    if (index === 4) {
      return this.t('Spring Boot 文档', 'Spring Boot docs');
    }
    return this.t('Spring 属性表', 'Spring properties');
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
    const selected: ExportDb[] = this.selectedDbs();
    if (selected.length === 0) {
      this.toast(this.t('请选择要导出的数据库', 'Select at least one database'));
      return;
    }
    Haptic.tap();
    this.showExportSheet = false;
    this.runExport(selected);
  }

  private async runExport(selected: ExportDb[]): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    this.exporting = true;
    Logger.info('Export',
      `开始导出数据库：${this.dbPart()}，格式 ${this.fmtName()}，语言 ${this.langName()}`,
      `Export started: ${this.dbPart()}, ${this.fmtName()}, ${this.langName()}`);
    const t0: number = Date.now();
    try {
      const results = await DbExporter.exportDatabases(
        ctx, selected, this.selLang, this.selFmt);
      if (results !== null && results.length > 0) {
        let bytes = 0;
        const counts: Map<string, number> = new Map<string, number>();
        for (let i = 0; i < results.length; i++) {
          bytes += results[i].bytes;
          if (!counts.has(results[i].database)) {
            counts.set(results[i].database, results[i].count);
          }
        }
        const parts: string[] = [];
        this.pushCountPart(parts, counts, 'commands');
        this.pushCountPart(parts, counts, 'pldb');
        this.pushCountPart(parts, counts, 'ohos');
        this.pushCountPart(parts, counts, 'fastapi');
        this.pushCountPart(parts, counts, 'spring');
        this.pushCountPart(parts, counts, 'springProps');
        const joined: string = parts.join(this.t('、', ', '));
        this.toast(this.t(
          `已导出 ${results.length} 份文件（${joined}，共 ${this.fmtSize(bytes)}）`,
          `Exported ${results.length} files (${joined}, ${this.fmtSize(bytes)} total)`));
        Logger.info('Export',
          `数据导出成功：${results.length} 份文件（${joined}），共 ${this.fmtSize(bytes)}，耗时 ${Date.now() - t0}ms`,
          `Export finished: ${results.length} files (${joined}), ${this.fmtSize(bytes)} in ${Date.now() - t0}ms`);
      }
    } catch (err) {
      this.toast(this.t('导出失败，请重试', 'Export failed, please retry'));
      Logger.error('Export',
        '数据导出失败或被取消',
        'Export failed or cancelled');
    }
    this.exporting = false;
  }

  // 各库导出条数的 toast 文案（counts 取每库首个文件的计数）
  private pushCountPart(parts: string[], counts: Map<string, number>, database: string): void {
    const hit: number | undefined = counts.get(database);
    if (hit === undefined) {
      return;
    }
    if (database === 'commands') {
      parts.push(this.t(`命令 ${hit} 条`, `${hit} commands`));
    } else if (database === 'pldb') {
      parts.push(this.t(`百科 ${hit} 条`, `${hit} encyclopedia entries`));
    } else if (database === 'ohos') {
      parts.push(this.t(`OHOS 文档 ${hit} 篇`, `${hit} OHOS docs`));
    } else if (database === 'fastapi') {
      parts.push(this.t(`FastAPI ${hit} 篇`, `${hit} FastAPI pages`));
    } else if (database === 'spring') {
      parts.push(this.t(`Spring ${hit} 篇`, `${hit} Spring pages`));
    } else {
      parts.push(this.t(`Spring 属性 ${hit} 项`, `${hit} Spring properties`));
    }
  }

  // 导出参数的日志展示名
  private dbPart(): string {
    const selected: ExportDb[] = this.selectedDbs();
    if (selected.length === 0) {
      return this.t('无', 'none');
    }
    const parts: string[] = [];
    for (const db of selected) {
      parts.push(this.dbTitle(db));
    }
    return parts.join('+');
  }

  private fmtName(): string {
    if (this.selFmt === ExportFormat.JSON) {
      return 'JSON';
    }
    return this.selFmt === ExportFormat.MD ? 'Markdown' : 'SQL';
  }

  private langName(): string {
    if (this.selLang === ExportLang.ZH) {
      return this.t('中文', 'Chinese');
    }
    return this.selLang === ExportLang.EN ? 'English' : this.t('中英两份', 'Chinese + English');
  }

  private previewText(): string {
    const selected: ExportDb[] = this.selectedDbs();
    if (selected.length === 0) {
      return this.t('请选择要导出的数据库', 'Select at least one database');
    }
    const ext: string = this.selFmt === ExportFormat.JSON ? 'json'
      : (this.selFmt === ExportFormat.MD ? 'md' : 'sql');
    const langTags: string[] = this.selLang === ExportLang.ZH ? ['zh']
      : (this.selLang === ExportLang.EN ? ['en'] : ['en', 'zh']);
    const names: string[] = [];
    for (const db of selected) {
      for (const tag of langTags) {
        names.push(DbExporter.fileBase(db) + '-' + tag + '.' + ext);
      }
    }
    if (names.length <= 3) {
      return names.join(' + ');
    }
    return names[0] + this.t(` 等 ${names.length} 个文件`, ` + ${names.length - 1} more`);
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
    NavDestination() {
      Column() {
        this.TopBar()
        Scroll() {
          Column({ space: 16 }) {
            this.AppInfoCard()
            this.RepoCard()
            this.FeatureCard()
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 32 + this.safeBottom })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Top)
      }
      .width('100%').height('100%')
      .backgroundColor(this.tc().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.tc().bg)
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text('‹').fontSize(28).fontColor(this.tc().text1)
      }
      .width(38).height(38).borderRadius(10)
      .onClick(() => {
        Haptic.tap();
        this.pathStack.pop();
      })

      Text(this.t('关于', 'About'))
        .fontSize(17).fontWeight(FontWeight.Bold)
        .fontColor(this.tc().text1)
        .layoutWeight(1).textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row().width(38).height(38)
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: this.topInset + 9, bottom: 9 })
  }

  // 应用信息：名称 / 版本 / 数据来源 / 运行方式
  @Builder
  InfoRow(label: string, value: string) {
    Row({ space: 12 }) {
      Text(label).fontSize(14).fontColor(this.tc().text3)
      Text(value)
        .fontSize(13.5).fontColor(this.tc().text2)
        .layoutWeight(1).textAlign(TextAlign.End)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  AppInfoCard() {
    Column({ space: 10 }) {
      this.InfoRow(this.t('应用', 'App'), this.t('令典 Termpedia', 'Termpedia'))
      this.InfoRow(this.t('版本', 'Version'),
        this.versionName !== '' ? this.versionName : this.t('未知', 'unknown'))
      this.InfoRow(this.t('数据来源', 'Data source'),
        this.t('linux-command · LinuxCommandLibrary · PLDB · OpenHarmony · FastAPI · Spring Boot',
          'linux-command · LinuxCommandLibrary · PLDB · OpenHarmony · FastAPI · Spring Boot'))
      this.InfoRow(this.t('运行方式', 'Mode'), this.t('全离线', 'Fully offline'))
    }
    .width('100%').padding(16)
    .backgroundColor(this.tc().surface)
    .borderRadius(18)
    .border({ width: 1, color: this.tc().border })
    .alignItems(HorizontalAlign.Start)
  }

  // 开源仓库：点击跳转 Gitee
  @Builder
  RepoCard() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(this.t('开源仓库', 'Open-source repo'))
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
        Text(this.t('开源的 HarmonyOS 离线开发知识库：Linux 命令、语言百科与多套官方文档，欢迎 Star、Issue 与共建',
          'Open-source offline dev knowledge base for HarmonyOS: Linux commands, encyclopedia & official docs. Stars and PRs welcome'))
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
    .width('100%').padding(16)
    .backgroundColor(this.tc().surface)
    .borderRadius(18)
    .border({ width: 1, color: this.tc().border })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.openRepo(); })
  }

  // 功能区：导出数据库 / 查看日志 / 数据说明
  @Builder
  FeatureCard() {
    Column({ space: 0 }) {
      // 导出数据库：JSON / Markdown / SQL
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text(this.t('导出数据库', 'Export database'))
            .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
          Text(this.t('命令、百科与四套文档库均可导出为 JSON / Markdown / SQL',
            'Export commands, encyclopedia & doc libraries as JSON / Markdown / SQL'))
            .fontSize(12).fontColor(this.tc().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.exporting) {
          LoadingProgress().width(20).height(20).color(this.tc().accent)
        } else {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(20).fontColor([this.tc().text3])
        }
      }
      .width('100%').padding(16)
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
          .fontSize(20).fontColor([this.tc().text3])
      }
      .width('100%').padding(16)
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
          .fontSize(20).fontColor([this.tc().text3])
      }
      .width('100%').padding(16)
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
    .width('100%')
    .backgroundColor(this.tc().surface)
    .borderRadius(18)
    .border({ width: 1, color: this.tc().border })
    .alignItems(HorizontalAlign.Start)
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
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            this.dbCell(0)
            this.dbCell(1)
          }
          Row({ space: 8 }) {
            this.dbCell(2)
            this.dbCell(3)
          }
          Row({ space: 8 }) {
            this.dbCell(4)
            this.dbCell(5)
          }
        }
        .width('100%')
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
    .padding({ left: 22, right: 22, top: 18, bottom: 24 + this.safeBottom })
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

  // 数据库勾选格：勾选时描边高亮 + 勾选角标
  @Builder
  dbCell(index: number) {
    Row({ space: 8 }) {
      Stack() {
        if (this.selDbs[index]) {
          Text('✓')
            .fontSize(12.5).fontWeight(FontWeight.Bold).fontColor(Color.White)
        }
      }
      .width(19).height(19).borderRadius(6)
      .backgroundColor(this.selDbs[index] ? this.tc().accent : Color.Transparent)
      .border({ width: 1.5, color: this.selDbs[index] ? this.tc().accent : this.tc().border })

      Text(this.dbTitle(index))
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor(this.selDbs[index] ? this.tc().text1 : this.tc().text2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: 10, right: 10, top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(this.selDbs[index] ? this.tc().surface2 : Color.Transparent)
    .border({ width: 1, color: this.selDbs[index] ? this.tc().accent : this.tc().border })
    .layoutWeight(1)
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.toggleDb(index); })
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
              '命令库来自开源项目 linux-command 与 LinuxCommandLibrary；语言百科来自 PLDB（Programming Language DataBase）；OpenHarmony 文档与接口来自 OpenHarmony 官方文档；FastAPI 文档来自 FastAPI 官方文档；Spring Boot 文档来自 Spring 官方文档（中文版由 docs.springframework.org.cn 提供）。以上均为公开数据集或官方文档，本应用以离线快照形式内置。',
              'Commands come from the open-source projects linux-command and LinuxCommandLibrary; the encyclopedia comes from PLDB; OpenHarmony docs and APIs come from the official OpenHarmony documentation; FastAPI docs from the official FastAPI documentation; Spring Boot docs from the official Spring documentation (Chinese edition via docs.springframework.org.cn). All are public datasets or official docs bundled as offline snapshots.'))
          this.notePara(
            this.t('文档快照版本', 'Doc snapshot versions'),
            this.t(
              '各文档库在构建时冻结为特定版本（如 Spring Boot 中文 4.1.1 / 英文 4.2.0，FastAPI、OpenHarmony 文档同理），中英文快照版本可能不同。上游发布新版后，应用内数据需随应用发版才会同步更新。',
              'Each doc library is frozen at build time to a specific version (e.g. Spring Boot 4.1.1 Chinese / 4.2.0 English; likewise for FastAPI and OpenHarmony docs), and Chinese/English snapshots may differ. After upstream releases, in-app data only updates with a new app release.'))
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
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 22, right: 22, top: 18, bottom: 18 + this.safeBottom })
    .backgroundColor(this.tc().surface)
  }
}
