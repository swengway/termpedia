import {
  Command, emptyCommand, TldrItem, CommandParam, ExitStatus, FileRef, InstallItem, SeeAlso
} from '../model/Command';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Env } from '../common/Env';
import { Haptic } from '../common/Haptic';
import { Ui } from '../common/Ui';
import { Effects } from '../common/Effects';
import { uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { CommandRepository } from '../data/CommandRepository';
import { UserStore, FavKind } from '../data/UserStore';
import { categoryName } from '../common/Categories';

@Component
export struct CommandDetailPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('favVersion') favVersion: number = 0;
  // 每层详情页持有自己的命令（从路由参数取得），
  // 不再用共享状态，否则从详情跳详情会覆盖下层页面
  @State cmd: Command = emptyCommand();

  @State isFav: boolean = false;
  @StorageProp('lightSense') lightSense: boolean = true;
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：正文滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;
  @State showBackTop: boolean = false;
  private detailScroller: Scroller = new Scroller();

  private scrollToTop(): void {
    Haptic.tap();
    this.detailScroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  private toastMaterial(): uiMaterial.Material {
    return this.lightSense ? Effects.immersive() : uiMaterial.Material.empty;
  }

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private async copyText(text: string): Promise<void> {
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

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  // 列表传入的是轻量对象（无详情字段），进入详情页后按 id 回查全量数据
  private async loadDetail(): Promise<void> {
    if (this.cmd.id === '') {
      return;
    }
    try {
      const full = await CommandRepository.instance.getById(this.cmd.id, this.lang);
      if (full !== null) {
        this.cmd = full;
      }
    } catch (err) {
      // 回查失败时保留列表传入的轻量数据
    }
  }

  private async loadFavState(): Promise<void> {
    if (this.cmd.id === '') {
      return;
    }
    this.isFav = await CommandRepository.instance.isFavorite(this.cmd.id);
  }

  // 相关命令跳转：按 name 回查后压入新的详情页
  private async openSeeAlso(s: SeeAlso): Promise<void> {
    try {
      const target = await CommandRepository.instance.getById(s.name, this.lang);
      if (target === null) {
        const msg = this.t('暂未收录该命令', 'Command not in library');
        if (Env.api26() && this.lightSense) {
          this.getUIContext().getPromptAction().showToast({
            message: msg,
            systemMaterial: this.toastMaterial()
          });
        } else {
          this.getUIContext().getPromptAction().showToast({ message: msg });
        }
        return;
      }
      this.pathStack.pushPathByName('CommandDetail', target);
    } catch (err) {
      // 查询失败时静默
    }
  }

  private async toggleFav(): Promise<void> {
    if (this.cmd.id === '') {
      return;
    }
    Haptic.tap();
    // 先落库再改 UI，失败时按钮状态保持不变
    const target = !this.isFav;
    try {
      if (target) {
        await CommandRepository.instance.addFavorite(this.cmd.id);
      } else {
        await CommandRepository.instance.removeFavorite(this.cmd.id);
      }
      this.isFav = target;
      this.favVersion += 1;
    } catch (err) {
      console.error('收藏操作失败');
    }
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Scroll(this.detailScroller) {
        Column() {
          this.TopBar()

          if (this.lang === Lang.ZH && !this.cmd.hasChinese) {
            this.WarnBanner()
          }

          this.TitleBlock()

          if (this.cmd.description !== '') {
            Text(this.cmd.description)
              .fontSize(14.5).fontColor(this.colors().text2).lineHeight(22)
              .width('100%').margin({ top: 12 })
          }

          if (this.cmd.tldr.length > 0) {
            this.SectionTitle('快速示例', 'TLDR')
            ForEach(this.cmd.tldr, (item: TldrItem) => {
              Column({ space: 8 }) {
                Text(item.title)
                  .fontSize(13.5).fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().text1).width('100%')
                this.TermBlock('bash', item.code)
              }
              .width('100%').margin({ bottom: 10 })
            }, (item: TldrItem, idx: number) => `${idx}_${item.title}`)
          }

          if (this.cmd.synopsis !== '') {
            this.SectionTitle('语法', 'Synopsis')
            Row({ space: 10 }) {
              Text(this.t('语法', 'Synopsis'))
                .fontSize(12).fontColor(this.colors().text3)
              Text(this.cmd.synopsis)
                .fontSize(14).fontColor(this.colors().text1).fontFamily('monospace')
                .layoutWeight(1)
              Stack() {
                this.CopyGlyph(this.colors().accent)
              }
              .width(28).height(28).borderRadius(8)
              .backgroundColor(this.colors().surface)
              .onClick(() => { this.copyText(this.cmd.synopsis); })
            }
            .width('100%').padding(12)
            .backgroundColor(this.colors().surface2)
            .borderRadius(12)
            .border({ width: 1, color: this.colors().border })
          }

          if (this.cmd.parameters.length > 0) {
            this.SectionTitle('参数', 'Parameters')
            ForEach(this.cmd.parameters, (p: CommandParam) => {
              this.ParamRow(p.flag, p.description)
            }, (p: CommandParam, idx: number) => `${p.flag}_${idx}`)
          }

          if (this.cmd.exitStatus.length > 0) {
            this.SectionTitle('退出状态', 'Exit Status')
            ForEach(this.cmd.exitStatus, (s: ExitStatus) => {
              this.ParamRow(s.code, s.description)
            }, (s: ExitStatus, idx: number) => `${s.code}_${idx}`)
          }

          if (this.cmd.files.length > 0) {
            this.SectionTitle('相关文件', 'Files')
            ForEach(this.cmd.files, (f: FileRef) => {
              Column({ space: 4 }) {
                Text(f.path)
                  .fontSize(13).fontColor(this.colors().accent).fontFamily('monospace')
                Text(f.description)
                  .fontSize(13.5).fontColor(this.colors().text2)
              }
              .alignItems(HorizontalAlign.Start).width('100%')
              .padding({ top: 8, bottom: 8 })
            }, (f: FileRef, idx: number) => `${f.path}_${idx}`)
          }

          if (this.cmd.caveats !== '') {
            this.SectionTitle('注意事项', 'Caveats')
            Text(this.cmd.caveats)
              .fontSize(14).fontColor(this.colors().text2).lineHeight(22).width('100%')
          }

          if (this.cmd.install.length > 0) {
            this.SectionTitle('安装', 'Install')
            ForEach(this.cmd.install, (i: InstallItem) => {
              this.TermBlock(i.manager, i.command)
            }, (i: InstallItem, idx: number) => `${i.manager}_${idx}`)
          }

          if (this.cmd.seeAlso.length > 0) {
            this.SectionTitle('相关命令', 'See Also')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.cmd.seeAlso, (s: SeeAlso) => {
                Text(`${s.name}(${s.section})`)
                  .fontSize(13).fontColor(this.colors().accent).fontFamily('monospace')
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .backgroundColor(this.colors().surface)
                  .borderRadius(999)
                  .border({ width: 1, color: this.colors().border })
                  .margin({ right: 8, bottom: 8 })
                  .onClick(() => { this.openSeeAlso(s); })
              }, (s: SeeAlso, idx: number) => `${s.name}_${idx}`)
            }
            .width('100%')
          }

          if (this.cmd.history !== '') {
            this.SectionTitle('历史', 'History')
            Text(this.cmd.history)
              .fontSize(14).fontColor(this.colors().text2).lineHeight(22).width('100%')
          }

          Column({ space: 6 }) {
            Text(this.t('数据来源：', 'Source: ') +
              (this.cmd.hasChinese ? 'linux-command (MIT)' : 'LinuxCommandLibrary (Apache-2.0)'))
              .fontSize(12.5).fontColor(this.colors().text3)
            if (this.cmd.packagesUpdated !== '') {
              Text(`${this.t('数据版本：', 'Data version: ')}${this.cmd.packagesUpdated}`)
                .fontSize(12.5).fontColor(this.colors().text3)
            }
          }
          .alignItems(HorizontalAlign.Start).width('100%')
          .margin({ top: 24 })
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
      .onScroll(() => {
        this.showBackTop = this.detailScroller.currentOffset().yOffset > 300;
      })

        // 返回顶部悬浮按钮（脱离顶部后淡入，点击平滑回顶）
        if (this.showBackTop) {
          Stack() {
            SymbolGlyph($r('sys.symbol.chevron_up'))
              .fontSize(16).fontColor([this.colors().accent])
          }
          .width(40).height(40).borderRadius(20)
          .backgroundColor(this.colors().surface)
          .border({ width: 1, color: this.colors().border })
          .shadow({ radius: 14, color: Ui.a('#000000', this.isDark ? 0.5 : 0.15), offsetX: 0, offsetY: 6 })
          .margin({ right: 16, bottom: this.safeBottom + 12 })
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.scale({ x: 0.6, y: 0.6 }))
            .combine(TransitionEffect.translate({ x: 0, y: 24 }))
            .animation({ duration: 220, curve: Curve.Friction }))
          .onClick(() => { this.scrollToTop(); })
        }
      }
      .width('100%').height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
    .onReady((ctx: NavDestinationContext) => {
      // 路由参数不透明，一次性断言为 Command（所有入口都传 Command 对象）
      const p: Command = ctx.pathInfo.param as Command;
      if (p !== null && p !== undefined) {
        this.cmd = p;
      }
      this.loadDetail();
      this.loadFavState();
      // 最近浏览埋点：每次进入详情记录一次
      UserStore.instance.recordView(FavKind.COMMAND, this.cmd.id).catch(() => {});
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

      Text(this.cmd.name)
        .fontSize(17).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent).fontFamily('monospace')
        .layoutWeight(1).textAlign(TextAlign.Center)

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
  WarnBanner() {
    Row({ space: 10 }) {
      Text('⚠').fontSize(18).fontColor(this.colors().amber)
      Column({ space: 2 }) {
        Text('该命令暂无中文翻译')
          .fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors().amber)
        Text('以下内容来自英文主库 LinuxCommandLibrary')
          .fontSize(12.5).fontColor(this.colors().amber)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').padding(12)
    .backgroundColor(this.colors().amberBg)
    .borderRadius(12)
    .margin({ top: 4 })
  }

  @Builder
  TitleBlock() {
    Row({ space: 8 }) {
      Text(this.cmd.name)
        .fontSize(30).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().text1).fontFamily('monospace')
      if (!this.cmd.hasChinese) {
        Text('EN')
          .fontSize(11).fontWeight(FontWeight.Bold).fontColor(this.colors().amber)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.colors().amberBg)
          .borderRadius(6)
      }
      Text(categoryName(this.cmd.category, this.lang))
        .fontSize(11).fontColor(this.colors().text2)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .backgroundColor(this.colors().surface2)
        .borderRadius(6)
        .border({ width: 1, color: this.colors().border })
    }
    .width('100%').margin({ top: 16 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SectionTitle(zh: string, en: string) {
    Text(this.lang === Lang.ZH ? zh : en)
      .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      .width('100%')
      .margin({ top: 24, bottom: 12 })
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
        Text('').width(10).height(10).borderRadius(5).backgroundColor('#FF5F56')
        Text('').width(10).height(10).borderRadius(5).backgroundColor('#FFBD2E')
        Text('').width(10).height(10).borderRadius(5).backgroundColor('#27C93F')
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

  @Builder
  ParamRow(flag: string, desc: string) {
    Column({ space: 4 }) {
      Text(flag)
        .fontSize(13).fontWeight(FontWeight.Bold)
        .fontColor(this.colors().accent).fontFamily('monospace')
      Text(desc)
        .fontSize(14).fontColor(this.colors().text2).lineHeight(21)
    }
    .alignItems(HorizontalAlign.Start).width('100%')
    .padding({ top: 10, bottom: 10 })
    .border({ width: { bottom: 1 }, color: this.colors().border })
  }
}