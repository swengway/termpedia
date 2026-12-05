import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

// 收藏/最近浏览的内容类型（favorites.kind / recent_views.kind）
export enum FavKind {
  COMMAND = 'command',
  PLDB = 'pldb',
  OHOS = 'ohos',
  FASTAPI = 'fastapi',
  SPRING = 'spring'
}

// 收藏/最近浏览条目（kind + 条目 id + 时间戳）
export interface FavEntry {
  kind: string;
  itemId: string;
  at: number;
}

// 新版收藏表：复合主键 (kind, item_id)，同一内容可跨类型收藏
const FAVORITES_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS favorites (
  kind TEXT NOT NULL,
  item_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (kind, item_id)
)`;

// 最近浏览表：复合主键 (kind, item_id)，重复查看只刷新时间戳
const RECENT_SCHEMA: string = `
CREATE TABLE IF NOT EXISTS recent_views (
  kind TEXT NOT NULL,
  item_id TEXT NOT NULL,
  viewed_at INTEGER NOT NULL,
  PRIMARY KEY (kind, item_id)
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
      // 旧版收藏表 (name, created_at) 迁移到新版 (kind, item_id, created_at)
      await this.migrateFavorites();
      // executeSql 一次只能执行一条语句，建表语句必须拆开调用
      await this.store.executeSql(FAVORITES_SCHEMA);
      await this.store.executeSql(RECENT_SCHEMA);
      await this.store.executeSql(HISTORY_SCHEMA);
    }
  }

  // 旧表结构检测：sqlite_master 查建表 SQL，无 kind 列则中转迁移（旧数据 kind='command'）。
  // RENAME 与 DROP 之间若崩溃，下次启动从 favorites_legacy 续传，旧收藏不丢失。
  private async migrateFavorites(): Promise<void> {
    const store = this.store;
    if (store === null) {
      return;
    }
    const rs = await store.querySql(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' " +
      "AND name IN ('favorites', 'favorites_legacy')");
    let favoritesSql: string = '';
    let hasLegacy: boolean = false;
    while (rs.goToNextRow()) {
      const name: string = rs.getString(rs.getColumnIndex('name'));
      if (name === 'favorites_legacy') {
        hasLegacy = true;
      } else {
        favoritesSql = rs.getString(rs.getColumnIndex('sql'));
      }
    }
    rs.close();
    // 新表已就位且无残留中转表：无需迁移
    if (favoritesSql !== '' && favoritesSql.indexOf('kind') >= 0 && !hasLegacy) {
      return;
    }
    // 旧结构：先重命名为中转表
    if (favoritesSql !== '' && favoritesSql.indexOf('kind') < 0) {
      await store.executeSql('ALTER TABLE favorites RENAME TO favorites_legacy');
      hasLegacy = true;
    }
    if (!hasLegacy) {
      return;
    }
    // 从中转表搬数据（首次迁移或崩溃后续传）
    await store.executeSql(FAVORITES_SCHEMA);
    await store.executeSql(
      "INSERT OR REPLACE INTO favorites (kind, item_id, created_at) " +
      "SELECT 'command', name, created_at FROM favorites_legacy");
    await store.executeSql('DROP TABLE favorites_legacy');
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

  // ===== 收藏（kind 维度） =====
  async addFavorite(kind: FavKind, id: string): Promise<void> {
    const store = await this.getStore();
    // INSERT OR REPLACE 保证重复收藏不因主键冲突报错
    await store.executeSql(
      'INSERT OR REPLACE INTO favorites (kind, item_id, created_at) VALUES (?, ?, ?)',
      [kind, id, Date.now()]
    );
  }

  async removeFavorite(kind: FavKind, id: string): Promise<void> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.equalTo('kind', kind);
    predicates.equalTo('item_id', id);
    await store.delete(predicates);
  }

  async isFavorite(kind: FavKind, id: string): Promise<boolean> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.equalTo('kind', kind);
    predicates.equalTo('item_id', id);
    const rs = await store.query(predicates, ['item_id']);
    const exists = rs.goToFirstRow();
    rs.close();
    return exists;
  }

  // 某类型的全部收藏（按收藏时间倒序）
  async listFavorites(kind: FavKind): Promise<FavEntry[]> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.equalTo('kind', kind);
    predicates.orderByDesc('created_at');
    return this.queryEntries(store, predicates, 'created_at');
  }

  // 全部类型的收藏（按收藏时间倒序，收藏页分组用）
  async listAllFavorites(): Promise<FavEntry[]> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('favorites');
    predicates.orderByDesc('created_at');
    return this.queryEntries(store, predicates, 'created_at');
  }

  // ===== 最近浏览 =====
  // 记录一次浏览（重复查看只刷新时间戳）；空 id 不落库，避免路由参数缺失时写入脏数据
  async recordView(kind: FavKind, id: string): Promise<void> {
    if (id === '') {
      return;
    }
    const store = await this.getStore();
    await store.executeSql(
      'INSERT OR REPLACE INTO recent_views (kind, item_id, viewed_at) VALUES (?, ?, ?)',
      [kind, id, Date.now()]
    );
  }

  // 最近浏览（按查看时间倒序，条数上限）
  async listRecentViews(limit: number): Promise<FavEntry[]> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('recent_views');
    predicates.orderByDesc('viewed_at');
    predicates.limitAs(limit);
    return this.queryEntries(store, predicates, 'viewed_at');
  }

  async clearRecentViews(): Promise<void> {
    const store = await this.getStore();
    const predicates = new relationalStore.RdbPredicates('recent_views');
    await store.delete(predicates);
  }

  private async queryEntries(
    store: relationalStore.RdbStore,
    predicates: relationalStore.RdbPredicates,
    timeColumn: string
  ): Promise<FavEntry[]> {
    const rs = await store.query(predicates, ['kind', 'item_id', timeColumn]);
    const entries: FavEntry[] = [];
    while (rs.goToNextRow()) {
      entries.push({
        kind: rs.getString(rs.getColumnIndex('kind')),
        itemId: rs.getString(rs.getColumnIndex('item_id')),
        at: rs.getLong(rs.getColumnIndex(timeColumn))
      });
    }
    rs.close();
    return entries;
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
