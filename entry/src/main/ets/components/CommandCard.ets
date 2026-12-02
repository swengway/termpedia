import { Command, emptyCommand } from '../model/Command';
import { Lang } from '../common/Theme';
import { categoryName } from '../common/Categories';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';

@Component
export struct CommandCard {
  cmd: Command = emptyCommand();
  showFavorite: boolean = false;          // 收藏页复用，显示心形移除按钮
  onFavTap: () => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedCmd') selectedCmd: Command = emptyCommand();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @State private pressed: boolean = false;

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.cmd.name)
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(Ui.colors(this.isDark).text1)
          .fontFamily('monospace')
          .layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (!this.cmd.hasChinese) {
          Text('EN')
            .fontSize(10).fontWeight(FontWeight.Bold)
            .fontColor(Ui.colors(this.isDark).amber)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(Ui.colors(this.isDark).amberBg)
            .borderRadius(6)
        }

        if (this.showFavorite) {
          Stack() {
            SymbolGlyph($r('sys.symbol.heart_fill'))
              .fontSize(18).fontColor(['#F87171'])
          }
          .width(30).height(30)
          .onClick(() => { this.onFavTap(); })
        }
      }.width('100%')

      Text(this.cmd.tagline)
        .fontSize(14).lineHeight(20)
        .fontColor(this.cmd.hasChinese ? Ui.colors(this.isDark).text2 : Ui.colors(this.isDark).amber)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Row()
            .width(7).height(7).borderRadius(3.5)
            .backgroundColor(Ui.colors(this.isDark).accent)
          Text(categoryName(this.cmd.category, this.lang))
            .fontSize(12.5).fontColor(Ui.colors(this.isDark).text2)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)

        if (this.cmd.packagesUpdated !== '') {
          Text(this.cmd.packagesUpdated)
            .fontSize(12).fontColor(Ui.colors(this.isDark).text3).maxLines(1)
        }
      }.width('100%')
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.pressed && this.pressGlow
      ? Ui.a(Ui.colors(this.isDark).accent, this.isDark ? 0.30 : 0.16)
      : Ui.colors(this.isDark).surface)
    .borderRadius(Ui.rCard)
    .border({
      width: 1.5,
      color: this.pressed && this.pressGlow
        ? Ui.a(Ui.colors(this.isDark).accent, 0.85)
        : Color.Transparent
    })
    .shadow({
      radius: this.pressed && this.pressGlow ? 30 : 16,
      color: this.pressed && this.pressGlow
        ? Ui.a(Ui.colors(this.isDark).accent, this.isDark ? 0.6 : 0.5)
        : Ui.a('#000000', this.isDark ? 0.45 : 0.06),
      offsetX: 0,
      offsetY: this.pressed && this.pressGlow ? 2 : 6
    })
    .scale({ x: this.pressed ? 0.965 : 1, y: this.pressed ? 0.965 : 1 })
    .margin({ bottom: 12 })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        animateTo({ duration: 90, curve: Curve.Sharp }, () => { this.pressed = true; });
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        animateTo({ duration: 200, curve: Curve.Friction }, () => { this.pressed = false; });
      }
    })
    .onClick(() => {
      Haptic.tap();
      this.selectedCmd = this.cmd;
      this.pathStack.pushPathByName('CommandDetail', this.cmd);
    })
  }
}
