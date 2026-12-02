import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';

/**
 * 沉浸式导航栏：
 * - 玻璃层通过 expandSafeArea 延伸到状态栏下方，内容仍在安全区内
 * - scrollY 从 0 增长到 96 时，底色 alpha 0.08 → 0.92，分隔线同步淡入（"光感"）
 * favState: -1 不显示收藏 / 0 未收藏 / 1 已收藏
 */
@Component
export struct NavBar {
  title: string = '';
  subtitle: string = '';
  showBack: boolean = false;
  trailingText: string = '';
  favState: number = -1;
  @Prop scrollY: number = 0;
  onFavTap: () => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();

  private solid(): number {
    return Ui.clamp01(this.scrollY / 96);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // ① 玻璃底（向上扩进状态栏）
      Column()
        .width('100%').height('100%')
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .backgroundColor(Ui.a(Ui.colors(this.isDark).bg, 0.08 + 0.84 * this.solid()))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])

      // ② 底部发丝线：随滚动淡入
      Column()
        .width('100%').height(1)
        .backgroundColor(Ui.a(Ui.colors(this.isDark).border, this.solid()))

      // ③ 内容行
      Row({ space: 2 }) {
        if (this.showBack) {
          Stack() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(20).fontColor([Ui.colors(this.isDark).text1])
          }
          .width(Ui.hit).height(Ui.hit).borderRadius(Ui.rBlock)
          .onClick(() => { this.pathStack.pop(); })
        } else {
          Stack() {
            Text('>_')
              .fontSize(13).fontWeight(FontWeight.Bold)
              .fontColor(Ui.colors(this.isDark).accent).fontFamily('monospace')
          }
          .width(32).height(32).borderRadius(10)
          .backgroundColor(Ui.colors(this.isDark).accentSoft)
          .margin({ left: 8 })
        }

        Column({ space: 1 }) {
          Text(this.title)
            .fontSize(Ui.fsTitle).fontWeight(FontWeight.Medium)
            .fontColor(Ui.colors(this.isDark).text1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subtitle !== '') {
            Text(this.subtitle)
              .fontSize(Ui.fsLabel).fontColor(Ui.colors(this.isDark).text3).maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: this.showBack ? 0 : 4 })

        if (this.trailingText !== '') {
          Text(this.trailingText)
            .fontSize(12).fontFamily('monospace')
            .fontColor(Ui.colors(this.isDark).text3)
            .padding({ left: 8, right: 8 })
        }

        if (this.favState >= 0) {
          Stack() {
            SymbolGlyph(this.favState === 1 ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(20)
              .fontColor([this.favState === 1 ? '#F87171' : Ui.colors(this.isDark).text2])
          }
          .width(Ui.hit).height(Ui.hit).borderRadius(Ui.rBlock)
          .onClick(() => { this.onFavTap(); })
        }
      }
      .width('100%').height(Ui.navH)
      .padding({ left: 4, right: 4 })
    }
    .width('100%')
  }
}