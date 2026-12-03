import { AppTheme, ThemeColors } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { SettingsPage } from './SettingsPage';
import { LogViewerPage } from './LogViewerPage';

// 左上角菜单按钮：点击打开侧边设置抽屉
@Component
export struct MenuButton {
  @StorageLink('drawerOpen') drawerOpen: boolean = false;
  @StorageProp('isDark') isDark: boolean = false;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  build() {
    Stack() {
      SymbolGlyph($r('sys.symbol.line_3_horizontal'))
        .fontSize(20).fontColor([this.tc().text1])
    }
    .width(46).height(46).borderRadius(23)
    .backgroundColor(this.tc().surface)
    .shadow({ radius: 12, color: Ui.a('#000000', this.isDark ? 0.4 : 0.10), offsetX: 0, offsetY: 4 })
    .onClick(() => {
      Haptic.tap();
      this.drawerOpen = true;
    })
  }
}

// 侧边抽屉：遮罩 + 左侧滑入面板，设置页整体嵌入；drawerView 为 'logs' 时切换为日志查看页
@Component
export struct AppDrawer {
  @StorageLink('drawerOpen') @Watch('onDrawerReq') drawerReq: boolean = false;
  @StorageLink('drawerView') view: string = 'settings';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('topInset') topInset: number = 0;
  @State private open: boolean = false;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  // 菜单按钮/遮罩点击都会切换 drawerOpen，这里统一驱动滑入/滑出动画
  private onDrawerReq(): void {
    if (this.drawerReq === this.open) {
      return;
    }
    if (this.drawerReq) {
      // 每次打开都回到设置页（上次可能停在日志页）
      AppStorage.setOrCreate('drawerView', 'settings');
    }
    this.getUIContext().animateTo({ duration: 280, curve: Curve.Friction }, () => {
      this.open = this.drawerReq;
    });
  }

  private close(): void {
    Haptic.tap();
    this.drawerReq = false;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.open) {
        // 遮罩层：点击关闭抽屉
        Column()
          .width('100%').height('100%')
          .backgroundColor(Ui.a('#000000', this.isDark ? 0.5 : 0.35))
          .transition(TransitionEffect.OPACITY.animation({ duration: 280, curve: Curve.Friction }))
          .onClick(() => { this.close(); })

        // 侧面板：设置页 / 日志查看页，日志页时面板展满全屏，方便宽表格滚动
        Stack({ alignContent: Alignment.TopEnd }) {
          if (this.view === 'logs') {
            LogViewerPage()
          } else {
            SettingsPage()
          }

          Stack() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(17).fontColor([this.tc().text1])
          }
          .width(38).height(38).borderRadius(19)
          .backgroundColor(this.tc().surface)
          .border({ width: 1, color: this.tc().border })
          .margin({ top: this.topInset + 14, right: 12 })
          .onClick(() => { this.close(); })
        }
        .width(this.view === 'logs' ? '100%' : '85%')
        .animation({ duration: 220, curve: Curve.Friction })
        .height('100%')
        .backgroundColor(this.tc().bg)
        .shadow({ radius: 36, color: Ui.a('#000000', this.isDark ? 0.5 : 0.18), offsetX: 12, offsetY: 0 })
        .transition(TransitionEffect.translate({ x: '-100%' })
          .animation({ duration: 280, curve: Curve.Friction }))
      }
    }
    .width('100%').height('100%')
    // 关闭时该空容器不可命中且不阻塞下层 Navigation 的触摸；
    // 打开时遮罩/面板作为子节点不受影响，正常接收点击
    .hitTestBehavior(HitTestMode.None)
  }
}
