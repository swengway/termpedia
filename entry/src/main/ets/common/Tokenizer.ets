/**
 * 查询侧分词器 —— 与构建端 tools/build_db.py 的 seg_tokenize 逐字一致。
 *
 * 变换规则（确定性、无词典，两端必须保持一致）：
 * - CJK 连续段（表意文字/假名/谚文）→ 重叠二元组（"磁盘阵列" → 磁盘/盘阵/阵列）；
 * - ASCII 字母数字连续段 → 小写词；
 * - 其余字符均为分隔符。
 *
 * 索引端（seg_* 列）与查询端都走同一变换，任意 ≥2 字符子串均可由其
 * bigram 的 AND 召回 —— 中文子串检索不再依赖 LIKE 全表扫描。
 */

export interface TextRun {
  text: string;
  cjk: boolean;
}

export function isCjkCode(code: number): boolean {
  return (code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)
    || (code >= 0xF900 && code <= 0xFAFF) || (code >= 0x20000 && code <= 0x2EBEF)
    || (code >= 0x30000 && code <= 0x3134A)
    || (code >= 0x3040 && code <= 0x30FF)
    || (code >= 0xAC00 && code <= 0xD7AF);
}

function isAsciiAlnumCode(code: number): boolean {
  return (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

/** 原文按"CJK 段 / ASCII 词段"切 run，其余字符为分隔符。 */
export function splitRuns(text: string): TextRun[] {
  const runs: TextRun[] = [];
  let buf: string = '';
  let bufCjk: boolean = false;
  let hasBuf: boolean = false;
  const flush = (): void => {
    if (hasBuf && buf !== '') {
      runs.push({ text: buf, cjk: bufCjk });
    }
    buf = '';
    hasBuf = false;
  };
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    const ch: string = text.charAt(i);
    if (isCjkCode(code)) {
      if (hasBuf && !bufCjk) {
        flush();
      }
      buf += ch;
      bufCjk = true;
      hasBuf = true;
    } else if (isAsciiAlnumCode(code)) {
      if (hasBuf && bufCjk) {
        flush();
      }
      buf += ch.toLowerCase();
      bufCjk = false;
      hasBuf = true;
    } else {
      flush();
    }
  }
  flush();
  return runs;
}

/** bigram 查询分词：与构建端 seg_tokenize 输出的 token 集合对齐。 */
export function tokenize(text: string): string[] {
  const runs: TextRun[] = splitRuns(text);
  const tokens: string[] = [];
  for (const run of runs) {
    if (run.cjk) {
      if (run.text.length === 1) {
        tokens.push(run.text);
      } else {
        for (let i: number = 0; i + 1 < run.text.length; i++) {
          tokens.push(run.text.substring(i, i + 2));
        }
      }
    } else {
      tokens.push(run.text);
    }
  }
  return tokens;
}

/** 高亮词条：CJK 整段（连续命中高亮为一块）+ ASCII 词，去重。 */
export function highlightTerms(kw: string): string[] {
  const runs: TextRun[] = splitRuns(kw);
  const terms: string[] = [];
  for (const run of runs) {
    if (terms.indexOf(run.text) < 0) {
      terms.push(run.text);
    }
  }
  return terms;
}

/** 纯 ASCII 字母数字（可含空格）查询 —— 走拼音 lane 的判定。 */
export function isAsciiWordQuery(kw: string): boolean {
  if (kw === '') {
    return false;
  }
  let hasAlnum: boolean = false;
  for (let i: number = 0; i < kw.length; i++) {
    const code: number = kw.charCodeAt(i);
    if (isAsciiAlnumCode(code)) {
      hasAlnum = true;
    } else if (code !== 32) {
      return false;
    }
  }
  return hasAlnum;
}
