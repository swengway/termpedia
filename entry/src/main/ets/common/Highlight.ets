/**
 * 命中高亮切分 + 摘要片段（snippet）提取。
 *
 * - highlightSegments：把文本按命中词切成 命中/非命中 片段流，供 HiText 的
 *   TextSpan 渲染；匹配为大小写不敏感，长词优先；
 * - buildSnippet：优先返回含命中的摘要；摘要无命中时从正文提取命中上下文窗口，
 *   用于列表卡片展示"命中位置"而非整段正文。
 */

export interface HiSeg {
  text: string;
  hit: boolean;
}

function normalizeTerms(terms: string[]): string[] {
  const norm: string[] = [];
  for (const t of terms) {
    if (t !== '' && norm.indexOf(t) < 0) {
      norm.push(t);
    }
  }
  // 长词优先：避免 "文件" 抢先吃掉 "文件系统" 的前缀
  return norm.slice().sort((a: string, b: string): number => b.length - a.length);
}

function matchAt(lowerText: string, pos: number, sortedTerms: string[]): number {
  for (const term of sortedTerms) {
    if (lowerText.indexOf(term, pos) === pos) {
      return term.length;
    }
  }
  return 0;
}

export function highlightSegments(text: string, terms: string[]): HiSeg[] {
  const segs: HiSeg[] = [];
  if (text === '') {
    return segs;
  }
  const sorted: string[] = normalizeTerms(terms).map((t: string): string => t.toLowerCase());
  if (sorted.length === 0) {
    segs.push({ text: text, hit: false });
    return segs;
  }
  const lowerText: string = text.toLowerCase();
  let pos: number = 0;
  while (pos < text.length) {
    const len: number = matchAt(lowerText, pos, sorted);
    if (len > 0) {
      segs.push({ text: text.substring(pos, pos + len), hit: true });
      pos += len;
    } else {
      let end: number = pos + 1;
      while (end < text.length && matchAt(lowerText, end, sorted) === 0) {
        end++;
      }
      segs.push({ text: text.substring(pos, end), hit: false });
      pos = end;
    }
  }
  return segs;
}

function firstHitIndex(lowerText: string, sortedTerms: string[]): number {
  let best: number = -1;
  for (const term of sortedTerms) {
    const idx: number = lowerText.indexOf(term);
    if (idx >= 0 && (best < 0 || idx < best)) {
      best = idx;
    }
  }
  return best;
}

/** 命中上下文窗口：前 24 字符 + 命中点 + 后 84 字符，越界加省略号。 */
function windowAround(text: string, hitPos: number): string {
  const start: number = Math.max(0, hitPos - 24);
  const end: number = Math.min(text.length, hitPos + 84);
  const prefix: string = start > 0 ? '…' : '';
  const suffix: string = end < text.length ? '…' : '';
  return prefix + text.substring(start, end) + suffix;
}

export function buildSnippet(summary: string, content: string, terms: string[]): string {
  const sorted: string[] = normalizeTerms(terms).map((t: string): string => t.toLowerCase());
  if (sorted.length === 0) {
    return summary;
  }
  const summaryHit: number = firstHitIndex(summary.toLowerCase(), sorted);
  if (summaryHit >= 0) {
    if (summary.length <= 110) {
      return summary;
    }
    return windowAround(summary, summaryHit);
  }
  const contentHit: number = firstHitIndex(content.toLowerCase(), sorted);
  if (contentHit >= 0) {
    return windowAround(content, contentHit);
  }
  return summary.length > 110 ? `${summary.substring(0, 110)}…` : summary;
}
