import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { HiText } from './HiText';

/**
 * OpenHarmony 接口方法搜索结果卡片（source = 'ohos_api'）。
 *
 * SearchHit.docId 形如 "docId#方法名"（构建端约定），点击跳转 'OhosDoc'
 * 并携带完整串，文档页按 '#' 拆分后自动过滤并展开目标方法。
 */
export interface OhosApiHit {
  routeParam: string;   // docId#name，跳转参数
  fullName: string;     // MessageSequence.dupFileDescriptor
  description: string;  // 含命中词的 snippet
  kitDisplay: string;
  docTitle: string;
}

export function emptyOhosApiHit(): OhosApiHit {
  return {
    routeParam: '',
    fullName: '',
    description: '',
    kitDisplay: '',
    docTitle: ''
  };
}

@Component
export struct OhosApiCard {
  api: OhosApiHit = emptyOhosApiHit();
  highlight: string[] = [];

  @StorageProp('isDark') isDark: boolean = false;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('pressGlow') pressGlow: boolean = true;
  @State private pressed: boolean = false;

  build() {
    Column({ space: 9 }) {
      Row({ space: 6 }) {
        Row()
          .width(7).height(7).borderRadius(3.5)
          .backgroundColor(Ui.colors(this.isDark).accent)
        Text(this.api.kitDisplay)
          .fontSize(12).fontColor(Ui.colors(this.isDark).text2)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }.width('100%')

      if (this.highlight.length > 0) {
        HiText({
          text: this.api.fullName,
          terms: this.highlight,
          fontSize: 16.5,
          color: Ui.colors(this.isDark).accent,
          accent: Ui.colors(this.isDark).accent,
          weight: FontWeight.Bold,
          maxLines: 2,
          lineH: 22,
          family: 'monospace'
        })
          .width('100%')
      } else {
        Text(this.api.fullName)
          .fontSize(16.5).fontWeight(FontWeight.Bold)
          .fontColor(Ui.colors(this.isDark).accent)
          .fontFamily('monospace')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.api.description !== '') {
        if (this.highlight.length > 0) {
          HiText({
            text: this.api.description,
            terms: this.highlight,
            fontSize: 13.5,
            color: Ui.colors(this.isDark).text2,
            accent: Ui.colors(this.isDark).accent,
            maxLines: 3,
            lineH: 19
          })
            .width('100%')
        } else {
          Text(this.api.description)
            .fontSize(13.5).lineHeight(19)
            .fontColor(Ui.colors(this.isDark).text2)
            .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }

      Row({ space: 6 }) {
        Text(this.api.docTitle)
          .fontSize(12.5).fontColor(Ui.colors(this.isDark).text3)
          .fontFamily('monospace')
          .layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('›')
          .fontSize(14).fontColor(Ui.colors(this.isDark).text3)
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
      if (this.api.routeParam === '') {
        return;
      }
      Haptic.tap();
      this.pathStack.pushPathByName('OhosDoc', this.api.routeParam);
    })
  }
}
