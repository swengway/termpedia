import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Lang } from '../common/Theme';
import { RawCommand } from '../model/Command';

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

export class DbHelper {
  static readonly instance: DbHelper = new DbHelper();

  // 种子数据版本：commands 表结构变化时 +1；rawfile 文件内容变化由大小指纹自动检测
  private static readonly DATA_VERSION: number = 3;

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
    this.enStore = await relationalStore.getRdbStore(context, {
      name: 'en.db',
      securityLevel: relationalStore.SecurityLevel.S1
    });
    this.zhStore = await relationalStore.getRdbStore(context, {
      name: 'zh.db',
      securityLevel: relationalStore.SecurityLevel.S1
    });

    if (this.enStore !== null) {
      await this.prepareStore(context, this.enStore, 'commands.en.json');
    }
    if (this.zhStore !== null) {
      await this.prepareStore(context, this.zhStore, 'commands.zh.json');
    }
  }

  // 建表 + 数据版本校验：版本不一致（含旧库、空库）时清空重灌种子数据
  private async prepareStore(
    context: common.Context,
    store: relationalStore.RdbStore,
    fileName: string
  ): Promise<void> {
    await this.dropOutdatedTable(store);
    await store.executeSql(SCHEMA);
    await store.executeSql(META_SCHEMA);

    const storedVersion = await this.readMeta(store, 'data_version');
    const storedSize = await this.readMeta(store, 'data_size');
    const rawSize = await this.rawFileSize(context, fileName);
    // 版本一致且文件大小没变才跳过；数据文件被替换后自动重灌
    if (storedVersion === `${DbHelper.DATA_VERSION}` && storedSize === `${rawSize}`) {
      return;
    }

    await store.executeSql('DELETE FROM commands');
    await this.importAll(context, store, fileName);
    await this.writeMeta(store, 'data_version', `${DbHelper.DATA_VERSION}`);
    await this.writeMeta(store, 'data_size', `${rawSize}`);
  }

  // rawfile 字节大小，作为数据文件内容指纹（不加载文件内容，开销极小）
  private async rawFileSize(context: common.Context, fileName: string): Promise<number> {
    const fd = await context.resourceManager.getRawFileDescriptor(fileName);
    const size = fd.length;
    context.resourceManager.closeRawFileDescriptor(fileName);
    return size;
  }

  // 旧版表缺少三级分类列时删除重建（commands 是只读种子表，可安全重建；用户数据在 UserStore）
  private async dropOutdatedTable(store: relationalStore.RdbStore): Promise<void> {
    const rs = await store.querySql('PRAGMA table_info(commands)');
    let hasCategoryL2 = false;
    while (rs.goToNextRow()) {
      if (rs.getString(rs.getColumnIndex('name')) === 'category_l2') {
        hasCategoryL2 = true;
        break;
      }
    }
    rs.close();
    if (!hasCategoryL2) {
      await store.executeSql('DROP TABLE IF EXISTS commands');
    }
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

  // 解析 rawfile JSON 并批量灌入（调用前已清空 commands 表）
  private async importAll(
    context: common.Context,
    store: relationalStore.RdbStore,
    fileName: string
  ): Promise<void> {
    const bytes = await context.resourceManager.getRawFileContent(fileName);
    const decoder = util.TextDecoder.create('utf-8');
    const jsonStr = decoder.decodeToString(bytes);
    const list: RawCommand[] = JSON.parse(jsonStr) as RawCommand[];

    const buckets: relationalStore.ValuesBucket[] = [];
    for (const item of list) {
      buckets.push({
        id: item.id,
        name: item.name,
        tagline: item.tagline,
        synopsis: item.synopsis,
        description: item.description,
        tldr: JSON.stringify(item.tldr),
        parameters: JSON.stringify(item.parameters),
        exit_status: JSON.stringify(item.exitStatus),
        files: JSON.stringify(item.files),
        caveats: item.caveats,
        history: item.history,
        install: JSON.stringify(item.install),
        see_also: JSON.stringify(item.seeAlso),
        packages_updated: item.packagesUpdated,
        category: item.category,
        category_l2: item.category_l2,
        category_l3: item.category_l3
      });
    }
    // 一次事务批量插入
    await store.batchInsert('commands', buckets);
  }
}