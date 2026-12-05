import { HiSeg, highlightSegments } from '../common/Highlight';

/**
 * 命中高亮文本：按 Highlight.highlightSegments 切分后用 TextSpan 渲染，
 * 命中片段着主题色 + 加粗。terms 为空时整段普通渲染（等价于 Text）。
 */
@Component
export struct HiText {
  text: string = '';
  terms: string[] = [];
  fontSize: number = 14;
  color: string = '#333333';
  accent: string = '#0066FF';
  weight: FontWeight = FontWeight.Normal;
  maxLines: number = 2;
  lineH: number = 20;
  family: string = 'HarmonyOS Sans';

  private buildSegs(): HiSeg[] {
    return highlightSegments(this.text, this.terms);
  }

  build() {
    Text() {
      ForEach(this.buildSegs(), (seg: HiSeg) => {
        Span(seg.text)
          .fontSize(this.fontSize)
          .fontColor(seg.hit ? this.accent : this.color)
          .fontWeight(seg.hit ? FontWeight.Bold : this.weight)
          .fontFamily(this.family)
      }, (seg: HiSeg, idx: number) => `${idx}_${seg.hit}_${seg.text.length}`)
    }
    .fontSize(this.fontSize)
    .fontColor(this.color)
    .maxLines(this.maxLines)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .lineHeight(this.lineH)
  }
}
