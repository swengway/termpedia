import { relationalStore } from '@kit.ArkData';
import { Lang } from '../common/Theme';
import { PldbSummary, mergePldbRaw } from '../model/Pldb';
import { DbHelper } from './DbHelper';

/**
 * PLDB（编程语言百科）数据层（预置库版本）。
 *
 * 数据由开发机构建进 termpedia_en/zh.db（languages 表 + raw 原文列），
 * 本类只负责查询；存储由 DbHelper 统一管理（拷贝、打开、就绪等待）。
 * 中文记录是部分字段的翻译，读取时以英文记录为底合并，语言特性等未翻译字段不丢失。
 */
export class PldbRepository {
  static readonly instance: PldbRepository = new PldbRepository();

  // 供页面在首次使用前等待就绪（百科页随首页常驻挂载，可能早于 EntryAbility 的 init()）
  async ready(): Promise<void> {
    await DbHelper.instance.ready();
  }

  // 供导出功能使用：返回指定语言的底层存储
  async getExportStore(lang: Lang): Promise<relationalStore.RdbStore | null> {
    return DbHelper.instance.tryStore(lang);
  }

  // ===== 查询 =====
  private static readonly SUMMARY_COLUMNS: string[] = [
    'id', 'name', 'appeared', 'creators', 'country', 'rank', 'pldb_score',
    'primary_tag', 'is_language', 'aka', 'summary', 'stars',
    'users_estimate', 'jobs_estimate', 'book_count'
  ];

  private enNameMap: Map<string, string> | null = null;
  private zhNameMap: Map<string, string> | null = null;

  async listSummaries(lang: Lang): Promise<PldbSummary[]> {
    await this.ready();
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enList: PldbSummary[] = await this.querySummaries(enStore);
    if (lang === Lang.EN) {
      return enList;
    }
    // 中文模式：以英文主库排序为准，逐条替换为中文记录，缺失回退英文
    const zhStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.ZH);
    const zhMap: Map<string, PldbSummary> = await this.loadSummaryMap(zhStore);
    const merged: PldbSummary[] = [];
    for (const enItem of enList) {
      const zhItem: PldbSummary | undefined = zhMap.get(enItem.id);
      merged.push(zhItem !== undefined ? zhItem : enItem);
    }
    return merged;
  }

  async getRawById(id: string, lang: Lang): Promise<string> {
    await this.ready();
    if (id === '') {
      return '';
    }
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    if (lang === Lang.ZH) {
      const zhStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.ZH);
      const zhRaw: string = await this.queryRaw(zhStore, id);
      if (zhRaw !== '') {
        // 中文记录是部分字段的翻译：以英文记录为底合并
        const enRaw: string = await this.queryRaw(enStore, id);
        return enRaw !== '' ? mergePldbRaw(zhRaw, enRaw) : zhRaw;
      }
    }
    return this.queryRaw(enStore, id);
  }

  // id → 显示名 缓存（关系跳转 chip 用），按语言各存一份
  async getNameMap(lang: Lang): Promise<Map<string, string>> {
    const cached: Map<string, string> | null = lang === Lang.ZH ? this.zhNameMap : this.enNameMap;
    if (cached !== null) {
      return cached;
    }
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(lang);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT id, name FROM languages');
    const map: Map<string, string> = new Map<string, string>();
    while (rs.goToNextRow()) {
      map.set(rs.getString(0), rs.getString(1));
    }
    rs.close();
    if (lang === Lang.ZH) {
      this.zhNameMap = map;
    } else {
      this.enNameMap = map;
    }
    return map;
  }

  // ===== 推荐流：随机语言 =====
  // 库内语言总数（推荐页统计横幅）
  async countAll(): Promise<number> {
    await this.ready();
    const store: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM languages');
    let n: number = 0;
    if (rs.goToFirstRow()) {
      n = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return n;
  }

  // 随机抽 count 条语言摘要（ORDER BY RANDOM()，每次结果不同）
  async listRandom(lang: Lang, count: number): Promise<PldbSummary[]> {
    await this.ready();
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enList: PldbSummary[] = await this.queryRandomSummaries(enStore, count);
    if (lang === Lang.EN || enList.length === 0) {
      return enList;
    }
    const ids: string[] = [];
    for (const s of enList) {
      ids.push(s.id);
    }
    const zhStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.ZH);
    const zhList: PldbSummary[] = await this.querySummariesByIds(zhStore, ids);
    const zhMap: Map<string, PldbSummary> = new Map<string, PldbSummary>();
    for (const s of zhList) {
      zhMap.set(s.id, s);
    }
    const merged: PldbSummary[] = [];
    for (const enItem of enList) {
      const zhItem: PldbSummary | undefined = zhMap.get(enItem.id);
      merged.push(zhItem !== undefined ? zhItem : enItem);
    }
    return merged;
  }

  // 按 id 集合批量查语言摘要（收藏页/最近浏览用）：
  // 英文主库为底，中文模式逐条替换中文记录，缺失回退英文
  async listSummariesByIds(ids: string[], lang: Lang): Promise<PldbSummary[]> {
    await this.ready();
    if (ids.length === 0) {
      return [];
    }
    const enStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.EN);
    const enList: PldbSummary[] = await this.querySummariesByIds(enStore, ids);
    if (lang === Lang.EN || enList.length === 0) {
      return enList;
    }
    const zhStore: relationalStore.RdbStore = await DbHelper.instance.store(Lang.ZH);
    const zhList: PldbSummary[] = await this.querySummariesByIds(zhStore, ids);
    const zhMap: Map<string, PldbSummary> = new Map<string, PldbSummary>();
    for (const s of zhList) {
      zhMap.set(s.id, s);
    }
    const merged: PldbSummary[] = [];
    for (const enItem of enList) {
      const zhItem: PldbSummary | undefined = zhMap.get(enItem.id);
      merged.push(zhItem !== undefined ? zhItem : enItem);
    }
    return merged;
  }

  // ===== 内部 =====
  private async querySummaries(store: relationalStore.RdbStore): Promise<PldbSummary[]> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('languages');
    predicates.orderByAsc('rank');
    const rs: relationalStore.ResultSet =
      await store.query(predicates, PldbRepository.SUMMARY_COLUMNS);
    const list: PldbSummary[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToSummary(rs));
    }
    rs.close();
    return list;
  }

  private async loadSummaryMap(store: relationalStore.RdbStore): Promise<Map<string, PldbSummary>> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('languages');
    const rs: relationalStore.ResultSet =
      await store.query(predicates, PldbRepository.SUMMARY_COLUMNS);
    const map: Map<string, PldbSummary> = new Map<string, PldbSummary>();
    while (rs.goToNextRow()) {
      const s: PldbSummary = this.rowToSummary(rs);
      map.set(s.id, s);
    }
    rs.close();
    return map;
  }

  // 随机抽语言摘要（推荐流）
  private async queryRandomSummaries(
    store: relationalStore.RdbStore,
    count: number
  ): Promise<PldbSummary[]> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT ' + PldbRepository.SUMMARY_COLUMNS.join(', ') +
      ' FROM languages ORDER BY RANDOM() LIMIT ?', [count]);
    const list: PldbSummary[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToSummary(rs));
    }
    rs.close();
    return list;
  }

  // 按 id 集合批量查摘要（推荐流中文合并）
  private async querySummariesByIds(
    store: relationalStore.RdbStore,
    ids: string[]
  ): Promise<PldbSummary[]> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('languages');
    predicates.in('id', ids);
    const rs: relationalStore.ResultSet =
      await store.query(predicates, PldbRepository.SUMMARY_COLUMNS);
    const list: PldbSummary[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToSummary(rs));
    }
    rs.close();
    return list;
  }

  private async queryRaw(store: relationalStore.RdbStore, id: string): Promise<string> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('languages');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates, ['raw']);
    let raw: string = '';
    if (rs.goToFirstRow()) {
      raw = rs.getString(rs.getColumnIndex('raw'));
    }
    rs.close();
    return raw;
  }

  private rowToSummary(rs: relationalStore.ResultSet): PldbSummary {
    const s: PldbSummary = {
      id: rs.getString(rs.getColumnIndex('id')),
      name: rs.getString(rs.getColumnIndex('name')),
      appeared: rs.getLong(rs.getColumnIndex('appeared')),
      creators: rs.getString(rs.getColumnIndex('creators')),
      country: rs.getString(rs.getColumnIndex('country')),
      rank: rs.getLong(rs.getColumnIndex('rank')),
      score: rs.getLong(rs.getColumnIndex('pldb_score')),
      primaryTag: rs.getString(rs.getColumnIndex('primary_tag')),
      isLanguage: rs.getLong(rs.getColumnIndex('is_language')) === 1,
      aka: rs.getString(rs.getColumnIndex('aka')),
      summary: rs.getString(rs.getColumnIndex('summary')),
      stars: rs.getLong(rs.getColumnIndex('stars')),
      usersEstimate: rs.getLong(rs.getColumnIndex('users_estimate')),
      jobsEstimate: rs.getLong(rs.getColumnIndex('jobs_estimate')),
      bookCount: rs.getLong(rs.getColumnIndex('book_count'))
    };
    return s;
  }
}
