import { OhosDoc, emptyOhosDoc } from '../model/Ohos';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { HiText } from './HiText';

/**
 * OpenHarmony API 文档搜索结果卡片。
 * 标题/摘要命中高亮（HiText），kit 徽标 + 文档数，点击进入文档详情。
 */
@Component
export struct OhosCard {
  doc: OhosDoc = emptyOhosDoc();
  highlight: string[] = [];

  @StorageProp('isDark') isDark: boolean = false;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  // 首页板块横滑进行中/刚结束：拦截点击，避免滑动被识别为点按
  @StorageProp('homeSwipeActive') swipeActive: boolean = false;
  @StorageProp('homeSwipeEndAt') swipeEndAt: number = 0;
  @State private pressed: boolean = false;

  private swipeBlocked(): boolean {
    return this.swipeActive || (Date.now() - this.swipeEndAt) < 400;
  }

  build() {
    Column({ space: 10 }) {
      if (this.highlight.length > 0) {
        HiText({
          text: this.doc.title,
          terms: this.highlight,
          fontSize: 17,
          color: Ui.colors(this.isDark).text1,
          accent: Ui.colors(this.isDark).accent,
          weight: FontWeight.Bold,
          maxLines: 2,
          lineH: 23,
          family: 'monospace'
        })
          .width('100%')
      } else {
        Text(this.doc.title)
          .fontSize(17).fontWeight(FontWeight.Bold)
          .fontColor(Ui.colors(this.isDark).text1)
          .fontFamily('monospace')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.doc.description !== '') {
        if (this.highlight.length > 0) {
          HiText({
            text: this.doc.description,
            terms: this.highlight,
            fontSize: 13.5,
            color: Ui.colors(this.isDark).text2,
            accent: Ui.colors(this.isDark).accent,
            maxLines: 3,
            lineH: 19
          })
            .width('100%')
        } else {
          Text(this.doc.description)
            .fontSize(13.5).lineHeight(19)
            .fontColor(Ui.colors(this.isDark).text2)
            .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }

      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Row()
            .width(7).height(7).borderRadius(3.5)
            .backgroundColor(Ui.colors(this.isDark).accent)
          Text(this.doc.kitDisplay !== '' ? this.doc.kitDisplay : this.doc.kit)
            .fontSize(12.5).fontColor(Ui.colors(this.isDark).text2)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)

        if (this.doc.apiCount > 0) {
          Text(`${this.doc.apiCount} API`)
            .fontSize(12).fontColor(Ui.colors(this.isDark).text3)
            .fontFamily('monospace')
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
      this.pathStack.pushPathByName('OhosDoc', this.doc.id);
    })
  }
}
