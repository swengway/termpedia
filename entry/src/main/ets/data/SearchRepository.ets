import { relationalStore } from '@kit.ArkData';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import { Logger } from '../common/Logger';
import { tokenize, isAsciiWordQuery } from '../common/Tokenizer';

/**
 * 聚合搜索结果（对应 search_doc 视图投影）。
 * source 标识数据来源（SourceRegistry）；tier 为排序层级（0 = 标题精确命中，
 * 越小越靠前），order 保留库内 bm25 序用于稳定排序。
 */
export interface SearchHit {
  docId: string;
  source: string;
  title: string;
  summary: string;
  content: string;
  group1: string;
  group2: string;
  hasChinese: boolean;
  tier: number;
  order: number;
}

/**
 * 全源聚合搜索 v2 —— 检索管道（按库执行，为 240 万行级数据源预留）：
 *
 * 1. Lane A  FTS bigram AND：查询经 Tokenizer.tokenize（与构建端 seg_* 变换一致）
 *            逐 token 列过滤前缀匹配，bm25 多列加权排序 —— 中文子串主力通道，
 *            倒排索引查询，数据量增长不影响复杂度；
 * 2. Lane A2 AND→OR 降级：AND 命中不足 15 且多 token 时，OR 查询补充召回（模糊匹配）；
 * 3. Lane B  拼音：纯 ASCII 查询且命中不足时，匹配 py_full/py_init（"cipan"/"cp"→磁盘）；
 * 4. Lane C  LIKE 兜底：FTS 异常或零命中时的最后防线（不再承担中文子串主力）；
 * 5. tier 重排：标题精确 > 标题前缀 > 标题包含 > 摘要包含 > 正文命中，层内保持 bm25 序。
 *
 * FTS 不可用（设备无 FTS5 等异常）时自动退化为纯 LIKE，功能不中断；
 * 中文模式：中文库命中优先，英文库补充未翻译条目（hasChinese = false）。
 */
export class SearchRepository {
  static readonly instance: SearchRepository = new SearchRepository();

  private static readonly LOG_TAG: string = 'SearchRepository';

  // bm25 列权重：title/seg_title 12, summary/seg_summary 4, seg_content 1, 拼音 3
  // 列序与 tools/build_db.py 的 FTS_SEARCH DDL 一一对应
  private static readonly BM25: string =
    'bm25(fts_search, 0.0, 0.0, 12.0, 4.0, 0.0, 12.0, 4.0, 1.0, 3.0, 3.0, 0.0, 0.0, 0.0)';

  async search(keyword: string, lang: Lang, limit: number): Promise<SearchHit[]> {
    const kw: string = keyword.trim();
    if (kw === '' || limit <= 0) {
      return [];
    }
    await DbHelper.instance.ready();

    const zhHits: SearchHit[] = lang === Lang.ZH
      ? await this.searchStore(Lang.ZH, kw, limit, true)
      : [];
    const enHits: SearchHit[] = lang === Lang.ZH
      ? await this.searchStore(Lang.EN, kw, limit, false)
      : await this.searchStore(Lang.EN, kw, limit, true);

    if (lang === Lang.EN) {
      return enHits;
    }
    // 中文模式：中文命中在前，英文库补充中文库没有的条目
    const seen: Set<string> = new Set<string>();
    const merged: SearchHit[] = [];
    for (const hit of zhHits) {
      const key: string = `${hit.source}_${hit.docId}`;
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(hit);
      }
    }
    for (const hit of enHits) {
      const key: string = `${hit.source}_${hit.docId}`;
      if (merged.length >= limit) {
        break;
      }
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(hit);
      }
    }
    return merged;
  }

  // ===== 单库检索管道：FTS AND → OR 降级 → 拼音 → LIKE 兜底 → tier 重排 =====
  private async searchStore(lang: Lang, kw: string, limit: number, hasChinese: boolean): Promise<SearchHit[]> {
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const tokens: string[] = tokenize(kw);
    const hits: SearchHit[] = [];
    const seen: Set<string> = new Set<string>();
    // 超采样：bm25 序先多取，tier 重排后再截断。
    // v4 起方法行（ohos_api）短小且数量大，bm25 得分偏高，窗口不足会挤占其他源，
    // 上限 200 → 400 保证标题命中的命令/百科条目能进入重排池
    const fetchLimit: number = Math.min(Math.max(limit * 4, 60), 400);

    // 1) Lane A：FTS bigram AND（中文子串 + 英文词统一通道）
    const andExpr: string = this.buildSegMatch(tokens, 'AND');
    if (andExpr !== '') {
      try {
        const rs: relationalStore.ResultSet = await store.querySql(
          'SELECT doc_id, source, title, summary, content, group1, group2 FROM fts_search ' +
          'WHERE fts_search MATCH ?1 ORDER BY ' + SearchRepository.BM25 + ' LIMIT ?2',
          [andExpr, fetchLimit]);
        this.collect(rs, hits, seen, hasChinese, 1);
      } catch (err) {
        Logger.error(SearchRepository.LOG_TAG, 'FTS AND 查询失败',
          'FTS AND query failed');
      }
    }

    // 2) Lane A2：多 token 且 AND 命中不足 → OR 模糊补充
    if (tokens.length > 1 && hits.length < 15) {
      const orExpr: string = this.buildSegMatch(tokens, 'OR');
      if (orExpr !== '') {
        try {
          const rs: relationalStore.ResultSet = await store.querySql(
            'SELECT doc_id, source, title, summary, content, group1, group2 FROM fts_search ' +
            'WHERE fts_search MATCH ?1 ORDER BY ' + SearchRepository.BM25 + ' LIMIT ?2',
            [orExpr, 40]);
          this.collect(rs, hits, seen, hasChinese, 2);
        } catch (err) {
          Logger.error(SearchRepository.LOG_TAG, 'FTS OR 查询失败',
            'FTS OR query failed');
        }
      }
    }

    // 3) Lane B：拼音（纯 ASCII 查询，如 "cipan" / "cp"）
    if (isAsciiWordQuery(kw) && hits.length < 10) {
      const pyExpr: string = this.buildPinyinMatch(kw);
      if (pyExpr !== '') {
        try {
          const rs: relationalStore.ResultSet = await store.querySql(
            'SELECT doc_id, source, title, summary, content, group1, group2 FROM fts_search ' +
            'WHERE fts_search MATCH ?1 ORDER BY ' + SearchRepository.BM25 + ' LIMIT ?2',
            [pyExpr, 40]);
          this.collect(rs, hits, seen, hasChinese, 3);
        } catch (err) {
          Logger.error(SearchRepository.LOG_TAG, '拼音查询失败',
            'Pinyin query failed');
        }
      }
    }

    // 4) Lane C：LIKE 兜底（FTS 异常 / 零命中时的最后防线）
    if (hits.length === 0) {
      const like: string = `%${kw}%`;
      const prefix: string = `${kw}%`;
      const rs: relationalStore.ResultSet = await store.querySql(
        'SELECT doc_id, source, title, summary, content, group1, group2 FROM search_doc ' +
        'WHERE title LIKE ?1 OR doc_id LIKE ?1 OR summary LIKE ?1 OR content LIKE ?1 ' +
        'ORDER BY CASE WHEN title = ?2 THEN 0 WHEN doc_id = ?2 THEN 1 ' +
        'WHEN title LIKE ?3 THEN 2 ELSE 3 END, title LIMIT ?4',
        [like, kw, prefix, fetchLimit]);
      this.collect(rs, hits, seen, hasChinese, 4);
    }

    // 5) tier 重排 + 截断
    this.rerank(hits, kw);
    return hits.length > limit ? hits.slice(0, limit) : hits;
  }

  private collect(rs: relationalStore.ResultSet, hits: SearchHit[], seen: Set<string>,
    hasChinese: boolean, tier: number): void {
    while (rs.goToNextRow()) {
      const hit: SearchHit = {
        docId: rs.getString(rs.getColumnIndex('doc_id')),
        source: rs.getString(rs.getColumnIndex('source')),
        title: rs.getString(rs.getColumnIndex('title')),
        summary: rs.getString(rs.getColumnIndex('summary')),
        content: rs.getString(rs.getColumnIndex('content')),
        group1: rs.getString(rs.getColumnIndex('group1')),
        group2: rs.getString(rs.getColumnIndex('group2')),
        hasChinese: hasChinese,
        tier: tier,
        order: hits.length
      };
      const key: string = `${hit.source}_${hit.docId}`;
      if (!seen.has(key)) {
        seen.add(key);
        hits.push(hit);
      }
    }
    rs.close();
  }

  /** tier 重排：标题精确(0) > 标题前缀(1) > 标题包含(2) > 摘要包含(3) > 正文(层基线)。 */
  private rerank(hits: SearchHit[], kw: string): void {
    const kwLower: string = kw.toLowerCase();
    for (const hit of hits) {
      const title: string = hit.title.toLowerCase();
      let tier: number = hit.tier;
      if (title === kwLower) {
        tier = 0;
      } else if (title.indexOf(kwLower) === 0) {
        tier = Math.min(tier, 1);
      } else if (title.indexOf(kwLower) >= 0) {
        tier = Math.min(tier, 2);
      } else if (hit.summary.toLowerCase().indexOf(kwLower) >= 0) {
        tier = Math.min(tier, 3);
      }
      hit.tier = tier;
    }
    hits.sort((a: SearchHit, b: SearchHit): number => {
      if (a.tier !== b.tier) {
        return a.tier - b.tier;
      }
      return a.order - b.order;
    });
  }

  /** bigram/词 token → 列过滤前缀匹配表达式；mode 为 'AND'（空格连接）或 'OR'。 */
  private buildSegMatch(tokens: string[], mode: string): string {
    const clean: string[] = [];
    for (const token of tokens) {
      const t: string = token.replace(/"/g, '');
      if (t !== '' && clean.indexOf(t) < 0) {
        clean.push(t);
      }
    }
    if (clean.length === 0) {
      return '';
    }
    const joiner: string = mode === 'OR' ? ' OR ' : ' ';
    const parts: string[] = [];
    for (const t of clean) {
      parts.push(`{seg_title seg_summary seg_content} : "${t}"*`);
    }
    return parts.join(joiner);
  }

  /** 拼音匹配：全拼连写前缀 OR 首字母连写前缀（"cipan"/"cp" → 磁盘）。 */
  private buildPinyinMatch(kw: string): string {
    const joined: string = kw.replace(/[^0-9a-zA-Z]/g, '').toLowerCase();
    if (joined.length < 2) {
      return '';
    }
    return `(py_full:"${joined}"* OR py_init:"${joined}"*)`;
  }
}
