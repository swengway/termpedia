import { relationalStore } from '@kit.ArkData';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import {
  OhosKit, OhosDoc, OhosDocBody, emptyOhosDoc, emptyOhosDocBody
} from '../model/Ohos';

/**
 * OpenHarmony Kit API 数据层（第 3 源）。
 *
 * 数据由开发机 tools/build_db.py 构建进 termpedia_en/zh.db
 * （ohos_docs 列表表 + ohos_doc_body 正文表 + search_doc 视图第三段 UNION ALL）。
 * 中英文是两份独立数据（以 id 为跨语言关联键），中文库查不到时回退英文库。
 */
export class OhosRepository {
  static readonly instance: OhosRepository = new OhosRepository();

  async ready(): Promise<void> {
    await DbHelper.instance.ready();
  }

  // Kit 列表（一 Kit 一行，49 个）：subsystem 取该 Kit 文档数最多的「主导子系统」，
  // 避免按 subsystem 分组时同一 Kit 在多个分组下重复出现（Basic Services Kit 跨 21 个子系统）
  async listKits(lang: Lang): Promise<OhosKit[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT d.kit AS kit, MAX(d.kit_name) AS kit_name, MAX(d.kit_display) AS kit_display, ' +
      '(SELECT d2.subsystem FROM ohos_docs d2 WHERE d2.kit = d.kit ' +
      ' GROUP BY d2.subsystem ORDER BY COUNT(*) DESC, d2.subsystem LIMIT 1) AS subsystem, ' +
      'COUNT(*) AS cnt ' +
      'FROM ohos_docs d GROUP BY d.kit ORDER BY cnt DESC, d.kit');
    const kits: OhosKit[] = [];
    while (rs.goToNextRow()) {
      const kit: OhosKit = {
        kit: rs.getString(rs.getColumnIndex('kit')),
        kitName: rs.getString(rs.getColumnIndex('kit_name')),
        kitDisplay: rs.getString(rs.getColumnIndex('kit_display')),
        subsystem: rs.getString(rs.getColumnIndex('subsystem')),
        docCount: rs.getLong(rs.getColumnIndex('cnt'))
      };
      kits.push(kit);
    }
    rs.close();
    return kits;
  }

  // 某 Kit 下的文档列表
  async listDocs(kitId: string, lang: Lang): Promise<OhosDoc[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('ohos_docs');
    predicates.equalTo('kit', kitId);
    predicates.orderByAsc('title');
    const rs: relationalStore.ResultSet = await store.query(predicates, OhosRepository.DOC_COLUMNS);
    const docs: OhosDoc[] = [];
    while (rs.goToNextRow()) {
      docs.push(this.rowToDoc(rs));
    }
    rs.close();
    return docs;
  }

  // 文档元信息（当前语言库 → 英文库回退）
  async getDoc(id: string, lang: Lang): Promise<OhosDoc | null> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    let doc: OhosDoc | null = await this.queryDoc(store, id);
    if (doc === null && lang === Lang.ZH) {
      const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
      doc = await this.queryDoc(enStore, id);
    }
    return doc;
  }

  // 文档正文（当前语言库 → 英文库回退），JSON 由构建期生成，结构可信
  async getDocBody(id: string, lang: Lang): Promise<OhosDocBody | null> {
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
    return this.parseBody(body);
  }

  // ===== 推荐流：随机文档 =====
  // 库内文档总数（推荐页统计横幅）
  async countDocs(): Promise<number> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM ohos_docs');
    let n: number = 0;
    if (rs.goToFirstRow()) {
      n = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return n;
  }

  // 随机抽 count 篇文档（ORDER BY RANDOM()，每次结果不同）
  async listRandomDocs(lang: Lang, count: number): Promise<OhosDoc[]> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT ' + OhosRepository.DOC_COLUMNS.join(', ') +
      ' FROM ohos_docs ORDER BY RANDOM() LIMIT ?', [count]);
    const docs: OhosDoc[] = [];
    while (rs.goToNextRow()) {
      docs.push(this.rowToDoc(rs));
    }
    rs.close();
    return docs;
  }

  // 按 id 集合批量查文档元信息（收藏页/最近浏览用）：
  // 当前语言库优先，中文模式缺失的 id 回退英文库补齐
  async listDocsByIds(ids: string[], lang: Lang): Promise<OhosDoc[]> {
    await this.ready();
    if (ids.length === 0) {
      return [];
    }
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const docs: OhosDoc[] = await this.queryDocsByIds(store, ids);
    if (lang !== Lang.ZH) {
      return docs;
    }
    // 中文库缺失的 id 回退英文库（zh 缺失 id 时 zh 库无独立收录，直接英文补齐）
    const found: Set<string> = new Set<string>();
    for (const d of docs) {
      found.add(d.id);
    }
    const missing: string[] = [];
    for (const id of ids) {
      if (!found.has(id)) {
        missing.push(id);
      }
    }
    if (missing.length === 0) {
      return docs;
    }
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enDocs: OhosDoc[] = await this.queryDocsByIds(enStore, missing);
    for (const d of enDocs) {
      docs.push(d);
    }
    return docs;
  }

  private async queryDocsByIds(
    store: relationalStore.RdbStore,
    ids: string[]
  ): Promise<OhosDoc[]> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('ohos_docs');
    predicates.in('id', ids);
    const rs: relationalStore.ResultSet =
      await store.query(predicates, OhosRepository.DOC_COLUMNS);
    const docs: OhosDoc[] = [];
    while (rs.goToNextRow()) {
      docs.push(this.rowToDoc(rs));
    }
    rs.close();
    return docs;
  }

  // ===== 内部 =====

  private static readonly DOC_COLUMNS: string[] = [
    'id', 'kit', 'kit_display', 'subsystem', 'title', 'category', 'file_type', 'file_prefix',
    'is_system_api', 'is_deprecated', 'description', 'import_stmt',
    'api_count', 'error_code_count', 'section_count'
  ];

  private async queryDoc(store: relationalStore.RdbStore, id: string): Promise<OhosDoc | null> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('ohos_docs');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet =
      await store.query(predicates, OhosRepository.DOC_COLUMNS);
    let doc: OhosDoc | null = null;
    if (rs.goToFirstRow()) {
      doc = this.rowToDoc(rs);
    }
    rs.close();
    return doc;
  }

  private async queryBody(store: relationalStore.RdbStore, id: string): Promise<string> {
    const predicates: relationalStore.RdbPredicates =
      new relationalStore.RdbPredicates('ohos_doc_body');
    predicates.equalTo('doc_id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates, ['body']);
    let body: string = '';
    if (rs.goToFirstRow()) {
      body = rs.getString(rs.getColumnIndex('body'));
    }
    rs.close();
    return body;
  }

  // JSON.parse 一次性转为命名模型；数组字段做类型兜底，缺失按空处理
  private parseBody(body: string): OhosDocBody {
    const result: OhosDocBody = emptyOhosDocBody();
    try {
      const parsed = JSON.parse(body) as OhosDocBody;
      if (Array.isArray(parsed.sections)) {
        result.sections = parsed.sections;
      }
      if (Array.isArray(parsed.apis)) {
        result.apis = parsed.apis;
      }
      if (Array.isArray(parsed.errorCodes)) {
        result.errorCodes = parsed.errorCodes;
      }
    } catch (err) {
      // 正文损坏时返回空结构，页面按无正文渲染
    }
    return result;
  }

  private rowToDoc(rs: relationalStore.ResultSet): OhosDoc {
    const doc: OhosDoc = emptyOhosDoc();
    doc.id = rs.getString(rs.getColumnIndex('id'));
    doc.kit = rs.getString(rs.getColumnIndex('kit'));
    doc.kitDisplay = rs.getString(rs.getColumnIndex('kit_display'));
    doc.subsystem = rs.getString(rs.getColumnIndex('subsystem'));
    doc.title = rs.getString(rs.getColumnIndex('title'));
    doc.category = rs.getString(rs.getColumnIndex('category'));
    doc.fileType = rs.getString(rs.getColumnIndex('file_type'));
    doc.filePrefix = rs.getString(rs.getColumnIndex('file_prefix'));
    doc.isSystemApi = rs.getLong(rs.getColumnIndex('is_system_api')) === 1;
    doc.isDeprecated = rs.getLong(rs.getColumnIndex('is_deprecated')) === 1;
    doc.description = rs.getString(rs.getColumnIndex('description'));
    doc.importStmt = rs.getString(rs.getColumnIndex('import_stmt'));
    doc.apiCount = rs.getLong(rs.getColumnIndex('api_count'));
    doc.errorCodeCount = rs.getLong(rs.getColumnIndex('error_code_count'));
    doc.sectionCount = rs.getLong(rs.getColumnIndex('section_count'));
    return doc;
  }
}
