import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Lang } from '../common/Theme';
import { RawCommand } from '../model/Command';
import { SyncCenter } from '../common/SyncCenter';

const SCHEMA: string = `
CREATE TABLE IF NOT EXISTS commands (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  tagline TEXT NOT NULL,
  synopsis TEXT,
  description TEXT,
  tldr TEXT,
  parameters TEXT,
  exit_status TEXT,
  files TEXT,
  caveats TEXT,
  history TEXT,
  install TEXT,
  see_also TEXT,
  packages_updated TEXT,
  category TEXT,
  category_l2 TEXT,
  category_l3 TEXT
)`;

const META_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)`;

const INDEX_SCHEMA_1: string =
  'CREATE INDEX IF NOT EXISTS idx_commands_category ON commands(category)';
const INDEX_SCHEMA_2: string =
  'CREATE INDEX IF NOT EXISTS idx_commands_category_l2 ON commands(category, category_l2)';

interface JsonRange {
  start: number;
  end: number;
}

export class DbHelper {
  static readonly instance: DbHelper = new DbHelper();

  // commands 表结构版本，结构变化时 +1，会自动重建种子表（用户数据在 UserStore，不受影响）
  private static readonly SCHEMA_VERSION: number = 2;
  private static readonly INSERT_CHUNK: number = 200;
  private static readonly LOG_TAG: string = 'DbHelper';

  private enStore: relationalStore.RdbStore | null = null;
  private zhStore: relationalStore.RdbStore | null = null;
  private readyPromise: Promise<void> | null = null;

  init(context: common.Context): Promise<void> {
    if (this.readyPromise === null) {
      this.readyPromise = this.doInit(context);
    }
    return this.readyPromise;
  }

  private async doInit(context: common.Context): Promise<void> {
    try {
      this.enStore = await relationalStore.getRdbStore(context, {
        name: 'en.db',
        securityLevel: relationalStore.SecurityLevel.S1
      });
      this.zhStore = await relationalStore.getRdbStore(context, {
        name: 'zh.db',
        securityLevel: relationalStore.SecurityLevel.S1
      });
    } catch (err) {
      SyncCenter.abort();
      hilog.error(0x0000, DbHelper.LOG_TAG, 'open database failed');
      return;
    }

    // 两种语言互不影响：一种失败时另一种仍可用，旧数据也不会被清空
    if (this.enStore !== null) {
      try {
        await this.syncStore(context, this.enStore, 'commands.en.json', 1);
      } catch (err) {
        hilog.error(0x0000, DbHelper.LOG_TAG, 'sync en data failed');
      }
    }
    if (this.zhStore !== null) {
      try {
        await this.syncStore(context, this.zhStore, 'commands.zh.json', 2);
      } catch (err) {
        hilog.error(0x0000, DbHelper.LOG_TAG, 'sync zh data failed');
      }
    }
    SyncCenter.finish();
  }

  /**
   * 增量同步：
   * - 首次安装（表为空）→ 全量导入并拉起更新对话框；
   * - 应用更新导致 rawfile 指纹变化 → 解析 JSON，只写入库中不存在的 id，已重合的自动跳过；
   * - 失败时不清库，用户原有数据保持可用。
   *
   * 用 rawfile 字节大小作为指纹：新增命令必然改变文件大小，命中时无需解析 34MB JSON，
   * 日常启动与“只改代码不改数据”的商店更新都能秒开。
   */
  private async syncStore(
    context: common.Context,
    store: relationalStore.RdbStore,
    fileName: string,
    fileIndex: number
  ): Promise<void> {
    await this.ensureSchema(store);

    const rowCount = await this.countRows(store);
    const rawSize = await this.rawFileSize(context, fileName);
    const syncKey = `${rawSize}`;
    const storedKey = await this.readMeta(store, 'sync_key');
    if (rowCount > 0 && storedKey === syncKey) {
      return;
    }

    const firstInstall = rowCount === 0;
    if (firstInstall) {
      // 第一次安装必定有数据要写，提前拉起对话框
      SyncCenter.begin();
    }
    SyncCenter.setFile(fileIndex, 2);

    // 1) 读取并解码数据文件
    SyncCenter.setPhase(1);
    const bytes = await context.resourceManager.getRawFileContent(fileName);
    const decoder = util.TextDecoder.create('utf-8');
    const jsonStr = decoder.decodeToString(bytes);

    // 2) 扫描顶层对象区间，避免一次性 JSON.parse 整个 34MB 数组造成内存峰值
    SyncCenter.setPhase(2);
    const ranges = this.scanTopLevelObjects(jsonStr);
    const total = ranges.length;
    SyncCenter.setTotal(total);

    const existing = await this.loadIdSet(store, rowCount);
    const buckets: relationalStore.ValuesBucket[] = [];
    const base = fileIndex === 1 ? 0 : 50;
    let lastPercent = -1;

    for (let i = 0; i < total; i++) {
      const range = ranges[i];
      let item: RawCommand | null = null;
      try {
        item = JSON.parse(jsonStr.substring(range.start, range.end)) as RawCommand;
      } catch (err) {
        item = null;
      }
      if (item !== null && typeof item.id === 'string' && item.id !== '' && !existing.has(item.id)) {
        existing.add(item.id);
        buckets.push(this.toBucket(item));
      }
      const percent = base + Math.floor((i + 1) * 20 / (total === 0 ? 1 : total));
      if (percent !== lastPercent) {
        lastPercent = percent;
        SyncCenter.setPercent(percent);
      }
      // 每 64 条让出一帧，保证更新进度条能持续刷新
      if ((i & 63) === 0) {
        await this.yieldFrame();
      }
    }

    // 3) 只写入新增命令；没有任何新增时对话框不会出现
    if (buckets.length > 0) {
      if (!SyncCenter.isShown()) {
        SyncCenter.begin();
        SyncCenter.setFile(fileIndex, 2);
      }
      SyncCenter.setAdded(buckets.length);
      SyncCenter.setPhase(3);
      for (let i = 0; i < buckets.length; i += DbHelper.INSERT_CHUNK) {
        const chunk = buckets.slice(i, i + DbHelper.INSERT_CHUNK);
        await store.batchInsert('commands', chunk);
        const done = Math.min(buckets.length, i + chunk.length);
        SyncCenter.setPercent(
          base + 20 + Math.floor(done * 30 / buckets.length));
        await this.yieldFrame();
      }
    }
    SyncCenter.setPercent(base + 50);

    // 只在成功写完后记录指纹；中途失败下次启动会自动重试
    await this.writeMeta(store, 'sync_key', syncKey);
  }

  // 表结构版本校验：旧库/缺列时重建 commands 表（种子表，可安全重建）
  private async ensureSchema(store: relationalStore.RdbStore): Promise<void> {
    await store.executeSql(META_SCHEMA);
    const storedVersion = await this.readMeta(store, 'schema_version');
    if (storedVersion === `${DbHelper.SCHEMA_VERSION}`) {
      await store.executeSql(SCHEMA);
    } else if (storedVersion === '' && (await this.hasColumn(store, 'commands', 'category_l2'))) {
      // 兼容上一版已建好的库，避免无谓地重灌 34MB 数据
      await store.executeSql(SCHEMA);
      await this.writeMeta(store, 'schema_version', `${DbHelper.SCHEMA_VERSION}`);
    } else {
      await store.executeSql('DROP TABLE IF EXISTS commands');
      await store.executeSql(SCHEMA);
      // 表被重建后必须重新导入
      await this.writeMeta(store, 'sync_key', '');
      await this.writeMeta(store, 'schema_version', `${DbHelper.SCHEMA_VERSION}`);
    }
    await store.executeSql(INDEX_SCHEMA_1);
    await store.executeSql(INDEX_SCHEMA_2);
  }

  private async hasColumn(
    store: relationalStore.RdbStore,
    table: string,
    column: string
  ): Promise<boolean> {
    try {
      const rs = await store.querySql(`PRAGMA table_info(${table})`);
      let found = false;
      while (rs.goToNextRow()) {
        if (rs.getString(rs.getColumnIndex('name')) === column) {
          found = true;
          break;
        }
      }
      rs.close();
      return found;
    } catch (err) {
      return false;
    }
  }

  private async countRows(store: relationalStore.RdbStore): Promise<number> {
    const rs = await store.querySql('SELECT COUNT(*) AS c FROM commands');
    let count = 0;
    if (rs.goToFirstRow()) {
      count = rs.getLong(0);
    }
    rs.close();
    return count;
  }

  private async loadIdSet(store: relationalStore.RdbStore, rowCount: number): Promise<Set<string>> {
    const set = new Set<string>();
    if (rowCount === 0) {
      return set;
    }
    const rs = await store.querySql('SELECT id FROM commands');
    while (rs.goToNextRow()) {
      const id = rs.getString(0);
      if (id !== '') {
        set.add(id);
      }
    }
    rs.close();
    return set;
  }

  /**
   * 扫描 JSON 数组中的顶层对象区间（只记录下标，不解析内容）。
   * 手写扫描而不是整段 JSON.parse，可把峰值内存从“全部命令对象”降到“单个对象”，
   * 同时也让导入进度可以精确到每一条。
   */
  private scanTopLevelObjects(json: string): JsonRange[] {
    const ranges: JsonRange[] = [];
    let depth = 0;
    let inString = false;
    let escaped = false;
    let start = -1;
    const len = json.length;
    for (let i = 0; i < len; i++) {
      const code = json.charCodeAt(i);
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

  private toBucket(item: RawCommand): relationalStore.ValuesBucket {
    return {
      id: this.str(item.id),
      name: this.str(item.name),
      tagline: this.str(item.tagline),
      synopsis: this.str(item.synopsis),
      description: this.str(item.description),
      tldr: JSON.stringify(item.tldr === undefined ? [] : item.tldr),
      parameters: JSON.stringify(item.parameters === undefined ? [] : item.parameters),
      exit_status: JSON.stringify(item.exitStatus === undefined ? [] : item.exitStatus),
      files: JSON.stringify(item.files === undefined ? [] : item.files),
      caveats: this.str(item.caveats),
      history: this.str(item.history),
      install: JSON.stringify(item.install === undefined ? [] : item.install),
      see_also: JSON.stringify(item.seeAlso === undefined ? [] : item.seeAlso),
      packages_updated: this.str(item.packagesUpdated),
      category: this.str(item.category),
      category_l2: this.str(item.category_l2),
      category_l3: this.str(item.category_l3)
    };
  }

  private str(value: string): string {
    return typeof value === 'string' ? value : '';
  }

  private async yieldFrame(): Promise<void> {
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, 0);
    });
  }

  async store(lang: Lang): Promise<relationalStore.RdbStore> {
    if (this.readyPromise !== null) {
      await this.readyPromise;
    }
    const s = lang === Lang.ZH ? this.zhStore : this.enStore;
    if (s === null) {
      throw new Error('数据库未初始化');
    }
    return s;
  }

  private async readMeta(store: relationalStore.RdbStore, key: string): Promise<string> {
    const rs = await store.querySql('SELECT value FROM meta WHERE key = ?', [key]);
    let value = '';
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

  // rawfile 字节大小，作为数据文件指纹（不加载文件内容，开销极小）
  private async rawFileSize(context: common.Context, fileName: string): Promise<number> {
    try {
      const fd = await context.resourceManager.getRawFileDescriptor(fileName);
      const size = fd.length;
      context.resourceManager.closeRawFileDescriptor(fileName);
      return size;
    } catch (err) {
      return 0;
    }
  }
}
