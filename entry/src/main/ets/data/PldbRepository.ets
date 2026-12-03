import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Lang } from '../common/Theme';
import { PldbSummary, PldbRawRecord, pldbStr, pldbNum, pldbBool, emptyPldbSummary, mergePldbRaw } from '../model/Pldb';
import { Logger } from '../common/Logger';

/**
 * PLDB（编程语言百科）数据层。
 *
 * 与命令库（DbHelper）同一套增量机制：
 * - rawfile 字节大小做指纹，未变化时启动秒过；
 * - 变化时扫描顶层对象区间、逐条解析，按内容哈希做差量比对；
 * - 新增 id → 插入，内容变化 → 删除重插（等价 upsert），上游删除 → 同步删除。
 * 上游 PLDB 每次发布 rank/score 都会变，因此不能像命令库那样"跳过已存在 id"，
 * 必须逐条比对内容哈希。raw 列保存原始 JSON，上游新增字段自动保留，代码零改动。
 */
const SCHEMA: string = `
CREATE TABLE IF NOT EXISTS languages (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  appeared INTEGER NOT NULL DEFAULT 0,
  creators TEXT NOT NULL DEFAULT '',
  country TEXT NOT NULL DEFAULT '',
  rank INTEGER NOT NULL DEFAULT 0,
  pldb_score INTEGER NOT NULL DEFAULT 0,
  primary_tag TEXT NOT NULL DEFAULT '',
  is_language INTEGER NOT NULL DEFAULT 1,
  aka TEXT NOT NULL DEFAULT '',
  summary TEXT NOT NULL DEFAULT '',
  stars INTEGER NOT NULL DEFAULT 0,
  users_estimate INTEGER NOT NULL DEFAULT 0,
  jobs_estimate INTEGER NOT NULL DEFAULT 0,
  book_count INTEGER NOT NULL DEFAULT 0,
  content_hash INTEGER NOT NULL DEFAULT 0,
  raw TEXT NOT NULL DEFAULT ''
)`;

const META_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)`;

const INDEX_SCHEMA_1: string =
  'CREATE INDEX IF NOT EXISTS idx_languages_rank ON languages(rank)';
const INDEX_SCHEMA_2: string =
  'CREATE INDEX IF NOT EXISTS idx_languages_tag ON languages(primary_tag)';

interface PldbJsonRange {
  start: number;
  end: number;
}

export class PldbRepository {
  static readonly instance: PldbRepository = new PldbRepository();

  // languages 表结构版本，结构变化时 +1，会自动重建并重导（种子表，可安全重建）
  private static readonly SCHEMA_VERSION: number = 1;
  private static readonly EN_FILE: string = 'pldb_en.json';
  private static readonly ZH_FILE: string = 'pldb_zh.json';
  private static readonly INSERT_CHUNK: number = 200;
  private static readonly LOG_TAG: string = 'PldbRepository';

  private enStore: relationalStore.RdbStore | null = null;
  private zhStore: relationalStore.RdbStore | null = null;
  private readyPromise: Promise<void> | null = null;
  private enNameMap: Map<string, string> | null = null;
  private zhNameMap: Map<string, string> | null = null;

  init(context: common.Context): Promise<void> {
    if (this.readyPromise === null) {
      this.readyPromise = this.doInit(context);
    }
    return this.readyPromise;
  }

  // 供页面在首次使用前等待导入完成（导入静默进行，页面自行展示 loading）
  async ready(): Promise<void> {
    if (this.readyPromise !== null) {
      await this.readyPromise;
    }
  }

  // 供导出功能使用：返回指定语言的底层存储（确保导入已完成）
  async getExportStore(lang: Lang): Promise<relationalStore.RdbStore | null> {
    await this.ready();
    return lang === Lang.ZH ? this.zhStore : this.enStore;
  }

  private async doInit(context: common.Context): Promise<void> {
    try {
      this.enStore = await relationalStore.getRdbStore(context, {
        name: 'pldb.db',
        securityLevel: relationalStore.SecurityLevel.S1
      });
    } catch (err) {
      hilog.error(0x0000, PldbRepository.LOG_TAG, 'open pldb en database failed');
      Logger.error('Pldb', '打开百科数据库失败', 'Failed to open PLDB database');
    }
    try {
      this.zhStore = await relationalStore.getRdbStore(context, {
        name: 'pldb_zh.db',
        securityLevel: relationalStore.SecurityLevel.S1
      });
    } catch (err) {
      hilog.error(0x0000, PldbRepository.LOG_TAG, 'open pldb zh database failed');
      Logger.error('Pldb', '打开中文百科数据库失败', 'Failed to open Chinese PLDB database');
    }
    // 两种语言互不影响：一种失败时另一种仍可用
    if (this.enStore !== null) {
      try {
        await this.syncStore(context, this.enStore, PldbRepository.EN_FILE, 'en');
      } catch (err) {
        hilog.error(0x0000, PldbRepository.LOG_TAG, 'sync pldb en data failed');
        Logger.error('Pldb', '同步英文百科数据失败', 'Failed to sync English PLDB data');
      }
    }
    if (this.zhStore !== null) {
      try {
        await this.syncStore(context, this.zhStore, PldbRepository.ZH_FILE, 'zh');
      } catch (err) {
        hilog.error(0x0000, PldbRepository.LOG_TAG, 'sync pldb zh data failed');
        Logger.error('Pldb', '同步中文百科数据失败', 'Failed to sync Chinese PLDB data');
      }
    }
  }

  // ===== 指纹增量同步 =====
  private async syncStore(
    context: common.Context,
    store: relationalStore.RdbStore,
    fileName: string,
    langTag: string
  ): Promise<void> {
    await this.ensureSchema(store);

    const rowCount: number = await this.countRows(store);
    const rawSize: number = await this.rawFileSize(context, fileName);
    const syncKey: string = `${rawSize}`;
    const storedKey: string = await this.readMeta(store, 'sync_key');
    if (rowCount > 0 && storedKey === syncKey) {
      return;
    }

    const started: number = Date.now();
    // 1) 读取并解码数据文件
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent(fileName);
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    const jsonStr: string = decoder.decodeToString(bytes);

    // 2) 扫描顶层对象区间，避免一次性 JSON.parse 整个 11MB 数组
    const ranges: PldbJsonRange[] = this.scanTopLevelObjects(jsonStr);
    const total: number = ranges.length;

    // 3) 加载现有 id → 内容哈希，逐条差量比对
    const existing: Map<string, number> = await this.loadHashMap(store);
    const seen: Set<string> = new Set<string>();
    const staleIds: string[] = [];
    const buckets: relationalStore.ValuesBucket[] = [];
    let added: number = 0;
    let updated: number = 0;

    for (let i = 0; i < total; i++) {
      const range: PldbJsonRange = ranges[i];
      const rawText: string = jsonStr.substring(range.start, range.end);
      const hash: number = this.hashString(rawText);
      let rec: PldbRawRecord | null = null;
      try {
        rec = JSON.parse(rawText) as PldbRawRecord;
      } catch (err) {
        rec = null;
      }
      if (rec !== null) {
        const id: string = pldbStr(rec, 'id');
        if (id !== '') {
          seen.add(id);
          const oldHash: number | undefined = existing.get(id);
          if (oldHash === undefined) {
            added++;
            buckets.push(this.toBucket(id, hash, rawText, rec));
          } else if (oldHash !== hash) {
            updated++;
            staleIds.push(id);
            buckets.push(this.toBucket(id, hash, rawText, rec));
          }
        }
      }
      // 每 64 条让出一帧，避免长时间占用主线程
      if ((i & 63) === 0) {
        await this.yieldFrame();
      }
    }

    // 4) 上游已删除的条目一并清理
    existing.forEach((hash: number, id: string) => {
      if (!seen.has(id)) {
        staleIds.push(id);
      }
    });

    // 5) 先删除变更/失效行，再统一插入（等价 upsert，不依赖 ON_CONFLICT 扩展参数）
    for (let i = 0; i < staleIds.length; i += 100) {
      const chunk: string[] = staleIds.slice(i, i + 100);
      const parts: string[] = [];
      for (let j = 0; j < chunk.length; j++) {
        parts.push(`?${j + 1}`);
      }
      await store.executeSql(
        `DELETE FROM languages WHERE id IN (${parts.join(',')})`, chunk);
    }
    for (let i = 0; i < buckets.length; i += PldbRepository.INSERT_CHUNK) {
      const chunk: relationalStore.ValuesBucket[] =
        buckets.slice(i, i + PldbRepository.INSERT_CHUNK);
      await store.batchInsert('languages', chunk);
      await this.yieldFrame();
    }

    // 只在成功写完后记录指纹；中途失败下次启动自动重试
    await this.writeMeta(store, 'sync_key', syncKey);
    this.enNameMap = null;
    this.zhNameMap = null;
    const removed: number = staleIds.length - updated;
    hilog.info(0x0000, PldbRepository.LOG_TAG,
      'pldb sync done: lang=%{public}s total=%{public}d added=%{public}d updated=%{public}d removed=%{public}d cost=%{public}dms',
      langTag, total, added, updated, removed, Date.now() - started);
    Logger.info('Pldb',
      `百科数据同步完成（${langTag}）：共 ${total} 条，新增 ${added}，更新 ${updated}，移除 ${removed}，耗时 ${Date.now() - started}ms`,
      `PLDB data synced (${langTag}): ${total} total, ${added} added, ${updated} updated, ${removed} removed, ${Date.now() - started}ms`);
  }

  // ===== 查询 =====
  private static readonly SUMMARY_COLUMNS: string[] = [
    'id', 'name', 'appeared', 'creators', 'country', 'rank', 'pldb_score',
    'primary_tag', 'is_language', 'aka', 'summary', 'stars',
    'users_estimate', 'jobs_estimate', 'book_count'
  ];

  async listSummaries(lang: Lang): Promise<PldbSummary[]> {
    await this.ready();
    const enStore: relationalStore.RdbStore | null = this.enStore;
    if (enStore === null) {
      return [];
    }
    const enList: PldbSummary[] = await this.querySummaries(enStore);
    if (lang === Lang.EN) {
      return enList;
    }
    // 中文模式：以英文主库排序为准，逐条替换为中文记录，缺失回退英文
    const zhStore: relationalStore.RdbStore | null = this.zhStore;
    if (zhStore === null) {
      return enList;
    }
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
    if (lang === Lang.ZH) {
      const zhRaw: string = await this.queryRaw(this.zhStore, id);
      if (zhRaw !== '') {
        // 中文记录是部分字段的翻译：以英文记录为底合并，语言特性等未翻译字段不丢失
        const enRaw: string = await this.queryRaw(this.enStore, id);
        return enRaw !== '' ? mergePldbRaw(zhRaw, enRaw) : zhRaw;
      }
    }
    return this.queryRaw(this.enStore, id);
  }

  // id → 显示名 缓存（关系跳转 chip 用），按语言各存一份，导入完成后失效重建
  async getNameMap(lang: Lang): Promise<Map<string, string>> {
    const cached: Map<string, string> | null = lang === Lang.ZH ? this.zhNameMap : this.enNameMap;
    if (cached !== null) {
      return cached;
    }
    await this.ready();
    const store: relationalStore.RdbStore | null =
      lang === Lang.ZH && this.zhStore !== null ? this.zhStore : this.enStore;
    if (store === null) {
      return new Map<string, string>();
    }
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

  private async queryRaw(store: relationalStore.RdbStore | null, id: string): Promise<string> {
    if (store === null) {
      return '';
    }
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
    const s: PldbSummary = emptyPldbSummary();
    s.id = rs.getString(rs.getColumnIndex('id'));
    s.name = rs.getString(rs.getColumnIndex('name'));
    s.appeared = rs.getLong(rs.getColumnIndex('appeared'));
    s.creators = rs.getString(rs.getColumnIndex('creators'));
    s.country = rs.getString(rs.getColumnIndex('country'));
    s.rank = rs.getLong(rs.getColumnIndex('rank'));
    s.score = rs.getLong(rs.getColumnIndex('pldb_score'));
    s.primaryTag = rs.getString(rs.getColumnIndex('primary_tag'));
    s.isLanguage = rs.getLong(rs.getColumnIndex('is_language')) === 1;
    s.aka = rs.getString(rs.getColumnIndex('aka'));
    s.summary = rs.getString(rs.getColumnIndex('summary'));
    s.stars = rs.getLong(rs.getColumnIndex('stars'));
    s.usersEstimate = rs.getLong(rs.getColumnIndex('users_estimate'));
    s.jobsEstimate = rs.getLong(rs.getColumnIndex('jobs_estimate'));
    s.bookCount = rs.getLong(rs.getColumnIndex('book_count'));
    return s;
  }

  private toBucket(id: string, hash: number, rawText: string,
    rec: PldbRawRecord): relationalStore.ValuesBucket {
    let summary: string = pldbStr(rec, 'githubRepo_description');
    if (summary === '') {
      summary = pldbStr(rec, 'wikipedia_summary');
    }
    const name: string = pldbStr(rec, 'name');
    return {
      id: id,
      name: name === '' ? id : name,
      appeared: pldbNum(rec, 'appeared'),
      creators: pldbStr(rec, 'creators'),
      country: pldbStr(rec, 'country'),
      rank: pldbNum(rec, 'rank'),
      pldb_score: pldbNum(rec, 'pldbScore'),
      primary_tag: pldbStr(rec, 'primaryTag'),
      is_language: pldbBool(rec, 'isLanguage') ? 1 : 0,
      aka: pldbStr(rec, 'aka'),
      summary: summary,
      stars: pldbNum(rec, 'githubRepo_stars'),
      users_estimate: pldbNum(rec, 'numberOfUsersEstimate'),
      jobs_estimate: pldbNum(rec, 'numberOfJobsEstimate'),
      book_count: pldbNum(rec, 'bookCount'),
      content_hash: hash,
      raw: rawText
    };
  }

  private async ensureSchema(store: relationalStore.RdbStore): Promise<void> {
    await store.executeSql(META_SCHEMA);
    const storedVersion: string = await this.readMeta(store, 'schema_version');
    if (storedVersion !== `${PldbRepository.SCHEMA_VERSION}`) {
      await store.executeSql('DROP TABLE IF EXISTS languages');
      await store.executeSql(SCHEMA);
      // 表被重建后必须重新导入
      await this.writeMeta(store, 'sync_key', '');
      await this.writeMeta(store, 'schema_version', `${PldbRepository.SCHEMA_VERSION}`);
    } else {
      await store.executeSql(SCHEMA);
    }
    await store.executeSql(INDEX_SCHEMA_1);
    await store.executeSql(INDEX_SCHEMA_2);
  }

  private async countRows(store: relationalStore.RdbStore): Promise<number> {
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM languages');
    let count: number = 0;
    if (rs.goToFirstRow()) {
      count = rs.getLong(0);
    }
    rs.close();
    return count;
  }

  private async loadHashMap(store: relationalStore.RdbStore): Promise<Map<string, number>> {
    const map: Map<string, number> = new Map<string, number>();
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT id, content_hash FROM languages');
    while (rs.goToNextRow()) {
      map.set(rs.getString(0), rs.getLong(1));
    }
    rs.close();
    return map;
  }

  /**
   * 扫描 JSON 数组中的顶层对象区间（只记录下标，不解析内容）。
   * 手写扫描而不是整段 JSON.parse，可把峰值内存从"全部对象"降到"单个对象"，
   * 同时让哈希比对可以精确到每一条。
   */
  private scanTopLevelObjects(json: string): PldbJsonRange[] {
    const ranges: PldbJsonRange[] = [];
    let depth: number = 0;
    let inString: boolean = false;
    let escaped: boolean = false;
    let start: number = -1;
    const len: number = json.length;
    for (let i = 0; i < len; i++) {
      const code: number = json.charCodeAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (code === 92) { // 反斜杠
          escaped = true;
        } else if (code === 34) { // 双引号
          inString = false;
        }
        continue;
      }
      if (code === 34) {
        inString = true;
      } else if (code === 123) { // {
        if (depth === 0) {
          start = i;
        }
        depth++;
      } else if (code === 125) { // }
        if (depth > 0) {
          depth--;
          if (depth === 0 && start >= 0) {
            ranges.push({ start: start, end: i + 1 });
            start = -1;
          }
        }
      }
    }
    return ranges;
  }

  // FNV-1a 32 位：移位加实现，避免浮点乘法精度损失
  private hashString(text: string): number {
    let h: number = 0x811c9dc5 | 0;
    const len: number = text.length;
    for (let i = 0; i < len; i++) {
      h = h ^ text.charCodeAt(i);
      h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) | 0;
    }
    return h;
  }

  private async rawFileSize(context: common.Context, fileName: string): Promise<number> {
    try {
      const fd = await context.resourceManager.getRawFileDescriptor(fileName);
      const size: number = fd.length;
      context.resourceManager.closeRawFileDescriptor(fileName);
      return size;
    } catch (err) {
      return 0;
    }
  }

  private async readMeta(store: relationalStore.RdbStore, key: string): Promise<string> {
    const rs: relationalStore.ResultSet =
      await store.querySql('SELECT value FROM meta WHERE key = ?', [key]);
    let value: string = '';
    if (rs.goToFirstRow()) {
      value = rs.getString(rs.getColumnIndex('value'));
    }
    rs.close();
    return value;
  }

  private async writeMeta(store: relationalStore.RdbStore, key: string, value: string): Promise<void> {
    await store.executeSql(
      'INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [key, value]);
  }

  private async yieldFrame(): Promise<void> {
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, 0);
    });
  }
}
