import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';

export interface TabMeta {
  key: string;
  zh: string;
  en: string;
  icon: Resource;
}

/**
 * 悬浮胶囊导航：与页面内容分离，压在内容之上（内容底部留 96vp 呼吸）。
 * 指示器用 translate + animation 滑动，而不是切 tab 时整块跳变。
 */
@Component
export struct GlassTabBar {
  tabs: TabMeta[] = [];
  @Prop currentIndex: number = 0;
  onSelect: (i: number) => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;

  @State private barW: number = 0;

  private itemW(): number {
    return this.tabs.length > 0 ? this.barW / this.tabs.length : 0;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // 滑动指示器
      Row()
        .width(Math.max(0, this.itemW() - 14)).height(40)
        .borderRadius(999)
        .backgroundColor(Ui.a(Ui.colors(this.isDark).accent, 0.15))
        .border({ width: 1, color: Ui.a(Ui.colors(this.isDark).accent, 0.28) })
        .translate({ x: this.itemW() * this.currentIndex + 7 })
        .animation({ duration: 320, curve: Curve.Friction })

      Row() {
        ForEach(this.tabs, (t: TabMeta, i: number) => {
          Column({ space: 3 }) {
            SymbolGlyph(t.icon)
              .fontSize(20)
              .fontColor([i === this.currentIndex ? Ui.colors(this.isDark).accent : Ui.colors(this.isDark).text3])
              .scale({
                x: i === this.currentIndex ? 1.06 : 1,
                y: i === this.currentIndex ? 1.06 : 1
              })
              .animation({ duration: 260, curve: Curve.Friction })
            Text(this.lang === Lang.ZH ? t.zh : t.en)
              .fontSize(9.5)
              .fontColor(i === this.currentIndex ? Ui.colors(this.isDark).accent : Ui.colors(this.isDark).text3)
          }
          .layoutWeight(1).height('100%')
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.onSelect(i); })
        }, (t: TabMeta) => t.key)
      }
      .width('100%').height('100%')
    }
    .width('100%').height(58)
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.barW = Number.parseFloat(newArea.width.toString());
    })
    // 悬浮质感三件套：毛玻璃 + 半透底 + 高光描边 + 外投影
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .backgroundColor(Ui.a(Ui.colors(this.isDark).surface, this.isDark ? 0.74 : 0.82))
    .borderRadius(999)
    .border({ width: 1, color: Ui.a('#FFFFFF', this.isDark ? 0.10 : 0.70) })
    .shadow({ radius: 28, color: Ui.a('#000000', this.isDark ? 0.55 : 0.16), offsetX: 0, offsetY: 10 })
    .clip(true)
  }
}