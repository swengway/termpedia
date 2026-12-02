import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const FAVORITES_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS favorites (
  name TEXT PRIMARY KEY,
  created_at INTEGER NOT NULL
)`;

const HISTORY_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS search_history (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  keyword TEXT NOT NULL,
  updated_at INTEGER NOT NULL
)`;

export class UserStore {
  static readonly instance: UserStore = new UserStore();

  private store: relationalStore.RdbStore | null = null;
  private readyPromise: Promise<void> | null = null;

  init(context: common.Context): Promise<void> {
    if (this.readyPromise === null) {
      this.readyPromise = this.doInit(context);
    }
    return this.readyPromise;
  }

  private async doInit(context: common.Context): Promise<void> {
    this.store = await relationalStore.getRdbStore(context, {
      name: 'user.db',
      securityLevel: relationalStore.SecurityLevel.S1
    });
    if (this.store !== null) {
      // executeSql 一次只能执行一条语句，两条建表语句必须拆开调用
      await this.store.executeSql(FAVORITES_SCHEMA);
      await this.store.executeSql(HISTORY_SCHEMA);
    }
  }

  private async getStore(): Promise<relationalStore.RdbStore> {
    if (this.readyPromise !== null) {
      await this.readyPromise;
    }
    if (this.store === null) {
      throw new Error('user.db 未初始化');
    }
    return this.store;
  }

  // ===== 收藏 =====
  async addFavorite(name: string): Promise<void> {
    const store = await this.getStore();
    // INSERT OR REPLACE 保证重复收藏不因主键冲突报错
    await store.executeSql(
      'INSERT OR REPLACE INTO favorites (name, created_at) VALUES (?, ?)',
      [name, Date.now()]
    );
  }

  async removeFavorite(name: string): Promise<void> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.equalTo('name', name);
    await store.delete(predicates);
  }

  async isFavorite(name: string): Promise<boolean> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.equalTo('name', name);
    const rs = await store.query(predicates, ['name']);
    const exists = rs.goToFirstRow();
    rs.close();
    return exists;
  }

  async listFavoriteNames(): Promise<string[]> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.orderByDesc('created_at');
    const rs = await store.query(predicates, ['name']);
    const names: string[] = [];
    while (rs.goToNextRow()) {
      names.push(rs.getString(rs.getColumnIndex('name')));
    }
    rs.close();
    return names;
  }

  // ===== 搜索历史 =====
  async addHistory(keyword: string): Promise<void> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('search_history');
    predicates.equalTo('keyword', keyword);
    const rs = await store.query(predicates, ['id']);
    if (rs.goToFirstRow()) {
      const id = rs.getLong(rs.getColumnIndex('id'));
      rs.close();
      const values: relationalStore.ValuesBucket = { updated_at: Date.now() };
      const updatePredicates = new relationalStore.RdbPredicates('search_history');
      updatePredicates.equalTo('id', id);
      await store.update(values, updatePredicates);
    } else {
      rs.close();
      const values: relationalStore.ValuesBucket = {
        keyword: keyword,
        updated_at: Date.now()
      };
      await store.insert('search_history', values);
    }
  }

  async listHistory(limit: number): Promise<string[]> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('search_history');
    predicates.orderByDesc('updated_at');
    predicates.limitAs(limit);
    const rs = await store.query(predicates, ['keyword']);
    const keywords: string[] = [];
    while (rs.goToNextRow()) {
      keywords.push(rs.getString(rs.getColumnIndex('keyword')));
    }
    rs.close();
    return keywords;
  }

  async clearHistory(): Promise<void> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('search_history');
    await store.delete(predicates);
  }
}