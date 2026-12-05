import { LengthMetrics } from '@kit.ArkUI';
import { FastapiSeg } from '../model/Fastapi';

/**
 * FastAPI 文档行内富文本段落（t/c/b/e/a 五种 seg）。
 *
 * Span 组件不支持点击事件（FAQ 1337/888），行内链接改用属性字符串方案：
 * MutableStyledString + GestureStyle（API 12+）经 TextController 绑定到 Text。
 * 纯文本段不注入 FONT 样式，继承 Text 组件属性；行内代码着色 + 底色胶囊；
 * 链接着色 + 下划线 + 点击手势，点击回调交由宿主解析（文档内跳转 / 外链提示）。
 * 属性字符串绑定需等组件挂载后生效（官方文档约束），故在 onAppear 中 setStyledString。
 */
@Component
export struct FaSegText {
  segs: FastapiSeg[] = [];
  textColor: string = '#666666';
  codeColor: string = '#666666';
  codeBg: string = '#33000000';
  linkColor: string = '#0066CC';
  sizeFp: number = 13.5;
  lineH: number = 21;
  bold: boolean = false;
  onLink: (href: string) => void = (href: string) => {};

  private controller: TextController = new TextController();
  private mss: MutableStyledString | null = null;

  aboutToAppear(): void {
    let content: string = '';
    const styles: StyleOptions[] = [];
    for (const seg of this.segs) {
      const start: number = content.length;
      const v: string = seg.v;
      if (v === '') {
        continue;
      }
      content += v;
      const len: number = v.length;
      if (seg.k === 'c') {
        // 行内代码：等宽 + 着色 + 底色胶囊
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.FONT,
          styledValue: new TextStyle({
            fontColor: this.codeColor,
            fontFamily: 'monospace',
            fontSize: LengthMetrics.fp(Math.max(11, this.sizeFp - 1))
          })
        });
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.BACKGROUND_COLOR,
          styledValue: new BackgroundColorStyle({ color: this.codeBg, radius: 3 })
        });
      } else if (seg.k === 'a') {
        // 链接：着色 + 下划线 + 点击手势
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.FONT,
          styledValue: new TextStyle({
            fontColor: this.linkColor,
            fontSize: LengthMetrics.fp(this.sizeFp)
          })
        });
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.DECORATION,
          styledValue: new DecorationStyle({
            type: TextDecorationType.Underline,
            color: this.linkColor
          })
        });
        const href: string = seg.href;
        if (href !== '') {
          styles.push({
            start: start,
            length: len,
            styledKey: StyledStringKey.GESTURE,
            styledValue: new GestureStyle({
              onClick: () => { this.onLink(href); }
            })
          });
        }
      } else if (seg.k === 'b') {
        // 粗体
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.FONT,
          styledValue: new TextStyle({
            fontColor: this.textColor,
            fontSize: LengthMetrics.fp(this.sizeFp),
            fontWeight: 600
          })
        });
      } else if (seg.k === 'e') {
        // 强调（斜体 + 粗体）
        styles.push({
          start: start,
          length: len,
          styledKey: StyledStringKey.FONT,
          styledValue: new TextStyle({
            fontColor: this.textColor,
            fontSize: LengthMetrics.fp(this.sizeFp),
            fontWeight: this.bold ? 700 : 600,
            fontStyle: FontStyle.Italic
          })
        });
      }
      // 't' 纯文本：不注入样式，继承 Text 组件基础属性
    }
    this.mss = new MutableStyledString(content, styles);
  }

  build() {
    Text(undefined, { controller: this.controller })
      .fontSize(this.sizeFp)
      .fontColor(this.textColor)
      .lineHeight(this.lineH)
      .fontWeight(this.bold ? FontWeight.Bold : FontWeight.Normal)
      .textAlign(TextAlign.Start)
      .onAppear(() => {
        if (this.mss !== null) {
          this.controller.setStyledString(this.mss);
        }
      })
  }
}
