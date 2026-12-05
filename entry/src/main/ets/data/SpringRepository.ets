import { relationalStore } from '@kit.ArkData';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import { parseDocBody } from './DocBodyParser';
import { FastapiBody } from '../model/Fastapi';
import {
  SpringSection, SpringPageSummary, SpringProperty, SpringPropCategory,
  emptySpringPageSummary
} from '../model/Spring';

/**
 * Spring Boot 官方文档数据层（第 5 源）。
 *
 * 数据由开发机 tools/build_db.py 构建进 termpedia_en/zh.db
 * （spring_pages 列表表 + spring_page_body 正文表 + spring_property
 * 应用属性表 + search_doc 视图第六段 UNION ALL）。
 *
 * 与 FastapiRepository 的关键差异：
 * - 中英文各自独立（zh 296 页 4.1.1 / en 298 页 4.2.0，id 跨语言关联 99.3%），
 *   getPage/getBody 严格按语言查询、不回退，双语对照由 SpringDocPage 双查实现；
 * - zh 模式列表在 listAllPages 内并入仅英文页（enOnly=true，列表尾部标记）；
 * - 分区聚合用 section_key（双语归一键），跨语言对齐。
 */
export class SpringRepository {
  static readonly instance: SpringRepository = new SpringRepository();

  async ready(): Promise<void> {
    await DbHelper.instance.ready();
  }

  // 分区列表（section_key 聚合，按目录顺序；zh 模式计数含仅英文页）
  async listSections(lang: Lang): Promise<SpringSection[]> {
    const pages: SpringPageSummary[] = await this.listAllPages(lang);
    const order: string[] = [];
    const map: Map<string, SpringSection> = new Map<string, SpringSection>();
    for (const p of pages) {
      const hit: SpringSection | undefined = map.get(p.sectionKey);
      if (hit === undefined) {
        map.set(p.sectionKey, { key: p.sectionKey, label: p.section, pageCount: 1 });
        order.push(p.sectionKey);
      } else {
        hit.pageCount += 1;
      }
    }
    const out: SpringSection[] = [];
    for (const key of order) {
      const sec: SpringSection | undefined = map.get(key);
      if (sec !== undefined) {
        out.push(sec);
      }
    }
    return out;
  }

  // 全部文档页（按目录顺序；zh 模式在尾部并入仅英文页，enOnly=true）
  async listAllPages(lang: Lang): Promise<SpringPageSummary[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const pages: SpringPageSummary[] = await this.queryPages(store,
      'SELECT ' + SpringRepository.COLUMNS.join(', ') +
      ' FROM spring_pages ORDER BY sort_order', []);
    if (lang !== Lang.ZH) {
      return pages;
    }
    // zh 模式：补入仅英文页（en 298 页中 zh 缺失的少数页，如 rabbitmq 自动配置拆分）
    const zhIds: Set<string> = new Set<string>();
    for (const p of pages) {
      zhIds.add(p.id);
    }
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enPages: SpringPageSummary[] = await this.queryPages(enStore,
      'SELECT ' + SpringRepository.COLUMNS.join(', ') +
      ' FROM spring_pages ORDER BY sort_order', []);
    for (const p of enPages) {
      if (!zhIds.has(p.id)) {
        p.enOnly = true;
        pages.push(p);
      }
    }
    return pages;
  }

  // 文档页元信息（严格按语言库，不回退；zh 缺失时返回 null，调用方决定是否查英文库）
  async getPage(id: string, lang: Lang): Promise<SpringPageSummary | null> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const pages: SpringPageSummary[] = await this.queryPages(store,
      'SELECT ' + SpringRepository.COLUMNS.join(', ') +
      ' FROM spring_pages WHERE id = ?', [id]);
    return pages.length > 0 ? pages[0] : null;
  }

  // 随机抽 count 篇文档页（推荐流，ORDER BY RANDOM()，每次结果不同；不含仅英文页并入）
  async listRandomPages(lang: Lang, count: number): Promise<SpringPageSummary[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    return this.queryPages(store,
      'SELECT ' + SpringRepository.COLUMNS.join(', ') +
      ' FROM spring_pages ORDER BY RANDOM() LIMIT ?', [`${count}`]);
  }

  // 按 id 集合批量查文档页元信息（收藏页/最近浏览用）：
  // 严格按语言库与 getPage 一致，但缺失 id 从另一语言库补齐（仅展示用，
  // 详情页仍按 SpringDocPage 双查逻辑回退）
  async listPagesByIds(ids: string[], lang: Lang): Promise<SpringPageSummary[]> {
    await this.ready();
    if (ids.length === 0) {
      return [];
    }
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const pages: SpringPageSummary[] = await this.queryPagesByIds(store, ids);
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
    const otherLang: Lang = lang === Lang.ZH ? Lang.EN : Lang.ZH;
    const otherStore: relationalStore.RdbStore = await DbHelper.instance.store(otherLang);
    const otherPages: SpringPageSummary[] = await this.queryPagesByIds(otherStore, missing);
    for (const p of otherPages) {
      pages.push(p);
    }
    return pages;
  }

  // 按 id 集合批量查（收藏页用，RdbPredicates.in 避免拼接 IN 占位符）
  private async queryPagesByIds(
    store: relationalStore.RdbStore,
    ids: string[]
  ): Promise<SpringPageSummary[]> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('spring_pages');
    predicates.in('id', ids);
    const rs: relationalStore.ResultSet =
      await store.query(predicates, SpringRepository.COLUMNS);
    const pages: SpringPageSummary[] = [];
    while (rs.goToNextRow()) {
      pages.push(this.rowToPage(rs));
    }
    rs.close();
    return pages;
  }

  // 文档正文（严格按语言库，不回退），JSON 由构建期生成，parseDocBody 规整
  async getBody(id: string, lang: Lang): Promise<FastapiBody | null> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('spring_page_body');
    predicates.equalTo('page_id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates, ['body']);
    let body: string = '';
    if (rs.goToFirstRow()) {
      body = rs.getString(rs.getColumnIndex('body'));
    }
    rs.close();
    if (body === '') {
      return null;
    }
    return parseDocBody(body);
  }

  // 库内文档页总数（不含仅英文页）
  async countAll(lang: Lang): Promise<number> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM spring_pages');
    let n: number = 0;
    if (rs.goToFirstRow()) {
      n = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return n;
  }

  // id 是否存在于任一语言库（站内链接解析判定用）
  async existsAny(id: string): Promise<boolean> {
    await this.ready();
    const zhPage: SpringPageSummary | null = await this.getPage(id, Lang.ZH);
    if (zhPage !== null) {
      return true;
    }
    const enPage: SpringPageSummary | null = await this.getPage(id, Lang.EN);
    return enPage !== null;
  }

  // 数据版本说明（meta.spring_version，形如 "4.1.1 (zh default)"，取首段展示）
  async versionNote(lang: Lang): Promise<string> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet = await store.querySql(
      "SELECT value FROM meta WHERE key = 'spring_version'");
    let raw: string = '';
    if (rs.goToFirstRow()) {
      raw = rs.getString(rs.getColumnIndex('value'));
    }
    rs.close();
    const spIdx: number = raw.indexOf(' ');
    return spIdx > 0 ? raw.substring(0, spIdx) : raw;
  }

  // 属性分类列表（GROUP BY category，按构建顺序）
  async listPropCategories(lang: Lang): Promise<SpringPropCategory[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT category, COUNT(*) AS cnt, MIN(sort_order) AS ord ' +
      'FROM spring_property GROUP BY category ORDER BY ord');
    const out: SpringPropCategory[] = [];
    while (rs.goToNextRow()) {
      out.push({
        category: rs.getString(rs.getColumnIndex('category')),
        itemCount: rs.getLong(rs.getColumnIndex('cnt'))
      });
    }
    rs.close();
    return out;
  }

  // 某分类下全部属性（按构建顺序）
  async listPropsByCategory(category: string, lang: Lang): Promise<SpringProperty[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    return this.queryProps(store,
      'SELECT name, description, default_value, category ' +
      'FROM spring_property WHERE category = ? ORDER BY sort_order', [category]);
  }

  // 属性搜索：名称前缀 > 名称包含 > 描述/分类包含（LIKE，\ 转义，量小无需 FTS）
  async searchProperties(keyword: string, lang: Lang, limit: number): Promise<SpringProperty[]> {
    await this.ready();
    const kw: string = keyword.trim();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    if (kw === '') {
      return [];
    }
    const esc: string = SpringRepository.escapeLike(kw);
    return this.queryProps(store,
      'SELECT name, description, default_value, category ' +
      'FROM spring_property ' +
      'WHERE name LIKE ? ESCAPE \'\\\' OR description LIKE ? ESCAPE \'\\\' OR category LIKE ? ESCAPE \'\\\' ' +
      'ORDER BY CASE WHEN name LIKE ? ESCAPE \'\\\' THEN 0 WHEN name LIKE ? ESCAPE \'\\\' THEN 1 ELSE 2 END, ' +
      'sort_order LIMIT ?',
      [`%${esc}%`, `%${esc}%`, `%${esc}%`, `${esc}%`, `%${esc}%`, `${limit}`]);
  }

  // 属性总数（速查页头部展示）
  async countProps(lang: Lang): Promise<number> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM spring_property');
    let n: number = 0;
    if (rs.goToFirstRow()) {
      n = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return n;
  }

  // ===== 内部 =====

  private static readonly COLUMNS: string[] = [
    'id', 'section', 'section_key', 'title', 'url', 'path_json', 'description',
    'depth', 'sort_order', 'block_count', 'has_error'
  ];

  // LIKE 通配符转义（\ % _），配合 ESCAPE '\'
  private static escapeLike(raw: string): string {
    return raw.replace(/\\/g, '\\\\').replace(/%/g, '\\%').replace(/_/g, '\\_');
  }

  private async queryPages(store: relationalStore.RdbStore, sql: string,
    args: string[]): Promise<SpringPageSummary[]> {
    const rs: relationalStore.ResultSet = await store.querySql(sql, args);
    const pages: SpringPageSummary[] = [];
    while (rs.goToNextRow()) {
      pages.push(this.rowToPage(rs));
    }
    rs.close();
    return pages;
  }

  private async queryProps(store: relationalStore.RdbStore, sql: string,
    args: string[]): Promise<SpringProperty[]> {
    const rs: relationalStore.ResultSet = await store.querySql(sql, args);
    const props: SpringProperty[] = [];
    while (rs.goToNextRow()) {
      props.push({
        name: rs.getString(rs.getColumnIndex('name')),
        description: rs.getString(rs.getColumnIndex('description')),
        defaultValue: rs.getString(rs.getColumnIndex('default_value')),
        category: rs.getString(rs.getColumnIndex('category'))
      });
    }
    rs.close();
    return props;
  }

  private rowToPage(rs: relationalStore.ResultSet): SpringPageSummary {
    const page: SpringPageSummary = emptySpringPageSummary();
    page.id = rs.getString(rs.getColumnIndex('id'));
    page.section = rs.getString(rs.getColumnIndex('section'));
    page.sectionKey = rs.getString(rs.getColumnIndex('section_key'));
    page.title = rs.getString(rs.getColumnIndex('title'));
    page.url = rs.getString(rs.getColumnIndex('url'));
    page.pathTitles = this.parsePathJson(rs.getString(rs.getColumnIndex('path_json')));
    page.description = rs.getString(rs.getColumnIndex('description'));
    page.depth = rs.getLong(rs.getColumnIndex('depth'));
    page.sortOrder = rs.getLong(rs.getColumnIndex('sort_order'));
    page.blockCount = rs.getLong(rs.getColumnIndex('block_count'));
    page.hasError = rs.getLong(rs.getColumnIndex('has_error')) !== 0;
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
