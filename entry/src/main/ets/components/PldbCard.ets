import { PldbSummary, emptyPldbSummary, pldbTagLabel, pldbFormatNum } from '../model/Pldb';
import { Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { HiText } from './HiText';

@Component
export struct PldbCard {
  item: PldbSummary = emptyPldbSummary();
  highlight: string[] = [];               // 搜索命中高亮词条（空 = 普通渲染）

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  // 首页板块横滑进行中/刚结束：拦截点击，避免滑动被识别为点按
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;
  @State private pressed: boolean = false;

  private swipeBlocked(): boolean {
    return this.swipeActive || (Date.now() - this.swipeEndAt) < 400;
  }

  private tagLabel(): string {
    return pldbTagLabel(this.item.primaryTag, this.lang);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        if (this.highlight.length > 0) {
          HiText({
            text: this.item.name,
            terms: this.highlight,
            fontSize: 18,
            color: Ui.colors(this.isDark).text1,
            accent: Ui.colors(this.isDark).accent,
            weight: FontWeight.Bold,
            maxLines: 1,
            lineH: 24,
            family: 'monospace'
          })
            .layoutWeight(1)
        } else {
          Text(this.item.name)
            .fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(Ui.colors(this.isDark).text1)
            .fontFamily('monospace')
            .layoutWeight(1).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.item.rank > 0) {
          Text(`#${this.item.rank}`)
            .fontSize(12).fontWeight(FontWeight.Bold)
            .fontColor(Ui.colors(this.isDark).accent)
            .fontFamily('monospace')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(Ui.colors(this.isDark).accentSoft)
            .borderRadius(8)
        }
      }.width('100%')

      if (this.item.summary !== '') {
        if (this.highlight.length > 0) {
          HiText({
            text: this.item.summary,
            terms: this.highlight,
            fontSize: 14,
            color: Ui.colors(this.isDark).text2,
            accent: Ui.colors(this.isDark).accent,
            maxLines: 2,
            lineH: 20
          })
            .width('100%')
        } else {
          Text(this.item.summary)
            .fontSize(14).lineHeight(20)
            .fontColor(Ui.colors(this.isDark).text2)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }

      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Row()
            .width(7).height(7).borderRadius(3.5)
            .backgroundColor(Ui.colors(this.isDark).accent)
          Text(this.tagLabel())
            .fontSize(12.5).fontColor(Ui.colors(this.isDark).text2)
            .maxLines(1)
        }

        if (this.item.appeared > 0) {
          Text(`${this.item.appeared}`)
            .fontSize(12.5).fontColor(Ui.colors(this.isDark).text3)
            .fontFamily('monospace')
        }

        if (this.item.stars > 0) {
          Text(`★ ${pldbFormatNum(this.item.stars)}`)
            .fontSize(12).fontColor(Ui.colors(this.isDark).text3)
            .fontFamily('monospace')
        }

        Blank()

        if (this.item.creators !== '') {
          Text(this.item.creators)
            .fontSize(12.5).fontColor(Ui.colors(this.isDark).text3)
            .maxLines(1)
            .constraintSize({ maxWidth: '46%' })
            .textOverflow({ overflow: TextOverflow.Ellipsis })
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
      if (this.swipeBlocked()) {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('PldbDetail', this.item.id);
    })
  }
}
