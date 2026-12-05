import { relationalStore } from '@kit.ArkData';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import {
  FastapiSection, FastapiPageSummary, FastapiBody, emptyFastapiPageSummary
} from '../model/Fastapi';
import { parseDocBody } from './DocBodyParser';

/**
 * FastAPI 官方文档数据层（第 4 源）。
 *
 * 数据由开发机 tools/build_db.py 构建进 termpedia_en/zh.db
 * （fastapi_pages 列表表 + fastapi_page_body 正文表 + search_doc 视图第五段 UNION ALL）。
 * 中英文是两份独立数据（以 id 为跨语言关联键），中文库查不到时回退英文库。
 */
export class FastapiRepository {
  static readonly instance: FastapiRepository = new FastapiRepository();

  async ready(): Promise<void> {
    await DbHelper.instance.ready();
  }

  // 分区列表（4 个分区：教程 / 高级指南等，按文档顺序）
  async listSections(lang: Lang): Promise<FastapiSection[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT section, COUNT(*) AS cnt, MIN(sort_order) AS ord ' +
      'FROM fastapi_pages GROUP BY section ORDER BY ord');
    const sections: FastapiSection[] = [];
    while (rs.goToNextRow()) {
      const sec: FastapiSection = {
        section: rs.getString(rs.getColumnIndex('section')),
        pageCount: rs.getLong(rs.getColumnIndex('cnt'))
      };
      sections.push(sec);
    }
    rs.close();
    return sections;
  }

  // 库内全部文档页（按目录顺序，单页目录浏览器用）
  async listAllPages(lang: Lang): Promise<FastapiPageSummary[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    return this.queryPages(store,
      'SELECT ' + FastapiRepository.COLUMNS.join(', ') +
      ' FROM fastapi_pages ORDER BY sort_order', []);
  }

  // 某分区下的文档页列表（按目录顺序）
  async listPages(section: string, lang: Lang): Promise<FastapiPageSummary[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    return this.queryPages(store,
      'SELECT ' + FastapiRepository.COLUMNS.join(', ') +
      ' FROM fastapi_pages WHERE section = ? ORDER BY sort_order', [section]);
  }

  // 文档页元信息（当前语言库 → 英文库回退）
  async getPage(id: string, lang: Lang): Promise<FastapiPageSummary | null> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    let page: FastapiPageSummary | null = await this.queryPage(store, id);
    if (page === null && lang === Lang.ZH) {
      const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
      page = await this.queryPage(enStore, id);
    }
    return page;
  }

  // 文档正文（当前语言库 → 英文库回退），JSON 由构建期生成，normalize 后结构可信
  async getBody(id: string, lang: Lang): Promise<FastapiBody | null> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    let body: string = await this.queryBody(store, id);
    if (body === '' && lang === Lang.ZH) {
      const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
      body = await this.queryBody(enStore, id);
    }
    if (body === '') {
      return null;
    }
    return parseDocBody(body);
  }

  // 库内文档页总数
  async countAll(lang: Lang): Promise<number> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM fastapi_pages');
    let n: number = 0;
    if (rs.goToFirstRow()) {
      n = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return n;
  }

  // 随机抽 count 篇文档页（推荐流，ORDER BY RANDOM()，每次结果不同）
  async listRandomPages(lang: Lang, count: number): Promise<FastapiPageSummary[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    return this.queryPages(store,
      'SELECT ' + FastapiRepository.COLUMNS.join(', ') +
      ' FROM fastapi_pages ORDER BY RANDOM() LIMIT ?', [`${count}`]);
  }

  // 按 id 集合批量查文档页元信息（收藏页/最近浏览用）：
  // 当前语言库优先，中文模式缺失的 id 回退英文库补齐
  async listPagesByIds(ids: string[], lang: Lang): Promise<FastapiPageSummary[]> {
    await this.ready();
    if (ids.length === 0) {
      return [];
    }
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const pages: FastapiPageSummary[] = await this.queryPagesByIds(store, ids);
    if (lang !== Lang.ZH) {
      return pages;
    }
    const found: Set<string> = new Set<string>();
    for (const p of pages) {
      found.add(p.id);
    }
    const missing: string[] = [];
    for (const id of ids) {
      if (!found.has(id)) {
        missing.push(id);
      }
    }
    if (missing.length === 0) {
      return pages;
    }
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enPages: FastapiPageSummary[] = await this.queryPagesByIds(enStore, missing);
    for (const p of enPages) {
      pages.push(p);
    }
    return pages;
  }

  // ===== 内部 =====

  private static readonly COLUMNS: string[] = [
    'id', 'section', 'title', 'url', 'path_json', 'description',
    'depth', 'sort_order', 'block_count'
  ];

  private async queryPage(store: relationalStore.RdbStore, id: string): Promise<FastapiPageSummary | null> {
    const pages: FastapiPageSummary[] = await this.queryPages(store,
      'SELECT ' + FastapiRepository.COLUMNS.join(', ') + ' FROM fastapi_pages WHERE id = ?', [id]);
    return pages.length > 0 ? pages[0] : null;
  }

  // 按 id 集合批量查（收藏页用，RdbPredicates.in 避免拼接 IN 占位符）
  private async queryPagesByIds(
    store: relationalStore.RdbStore,
    ids: string[]
  ): Promise<FastapiPageSummary[]> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('fastapi_pages');
    predicates.in('id', ids);
    const rs: relationalStore.ResultSet =
      await store.query(predicates, FastapiRepository.COLUMNS);
    const pages: FastapiPageSummary[] = [];
    while (rs.goToNextRow()) {
      pages.push(this.rowToPage(rs));
    }
    rs.close();
    return pages;
  }

  private async queryPages(store: relationalStore.RdbStore, sql: string,
    args: string[]): Promise<FastapiPageSummary[]> {
    const rs: relationalStore.ResultSet = await store.querySql(sql, args);
    const pages: FastapiPageSummary[] = [];
    while (rs.goToNextRow()) {
      pages.push(this.rowToPage(rs));
    }
    rs.close();
    return pages;
  }

  private async queryBody(store: relationalStore.RdbStore, id: string): Promise<string> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('fastapi_page_body');
    predicates.equalTo('page_id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates, ['body']);
    let body: string = '';
    if (rs.goToFirstRow()) {
      body = rs.getString(rs.getColumnIndex('body'));
    }
    rs.close();
    return body;
  }

  private rowToPage(rs: relationalStore.ResultSet): FastapiPageSummary {
    const page: FastapiPageSummary = emptyFastapiPageSummary();
    page.id = rs.getString(rs.getColumnIndex('id'));
    page.section = rs.getString(rs.getColumnIndex('section'));
    page.title = rs.getString(rs.getColumnIndex('title'));
    page.url = rs.getString(rs.getColumnIndex('url'));
    page.pathTitles = this.parsePathJson(rs.getString(rs.getColumnIndex('path_json')));
    page.description = rs.getString(rs.getColumnIndex('description'));
    page.depth = rs.getLong(rs.getColumnIndex('depth'));
    page.sortOrder = rs.getLong(rs.getColumnIndex('sort_order'));
    page.blockCount = rs.getLong(rs.getColumnIndex('block_count'));
    return page;
  }

  // path_json 为构建期生成的紧凑 JSON 数组，损坏时按空处理
  private parsePathJson(raw: string): string[] {
    if (raw === '') {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as string[];
      if (Array.isArray(parsed)) {
        return parsed;
      }
    } catch (err) {
      // 损坏按空处理
    }
    return [];
  }
}
