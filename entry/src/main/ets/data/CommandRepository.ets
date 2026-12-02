import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Lang } from '../common/Theme';
import {
  CATEGORY_L1_META, SUBCATEGORY_META, CATEGORY_OTHER_KEY,
  CategoryInfo, SubcategoryInfo
} from '../common/Categories';
import {
  Command, TldrItem, CommandParam, ExitStatus, FileRef, InstallItem, SeeAlso
} from '../model/Command';
import { DbHelper } from './DbHelper';
import { UserStore } from './UserStore';

export class CommandRepository {
  static readonly instance: CommandRepository = new CommandRepository();

  private db: DbHelper = DbHelper.instance;

  // 同时初始化命令库和用户库
  async init(context: common.Context): Promise<void> {
    await this.db.init(context);
    await UserStore.instance.init(context);
  }

  // ===== 命令列表 / 详情 =====
  async list(lang: Lang, limit: number): Promise<Command[]> {
    const enStore = await this.db.store(Lang.EN);
    const enList = await this.loadAll(enStore, limit);

    if (lang === Lang.EN) {
      return enList;
    }

    const zhStore = await this.db.store(Lang.ZH);
    const zhMap = await this.loadMap(zhStore);
    const merged: Command[] = [];
    for (const enCmd of enList) {
      const zhCmd = zhMap.get(enCmd.id);
      if (zhCmd !== undefined) {
        zhCmd.hasChinese = true;
        // 分类为语言无关属性，统一以英文主库为准，防止翻译库分类字段过时
        zhCmd.category = enCmd.category;
        zhCmd.categoryL2 = enCmd.categoryL2;
        zhCmd.categoryL3 = enCmd.categoryL3;
        merged.push(zhCmd);
      } else {
        enCmd.hasChinese = false;
        merged.push(enCmd);
      }
    }
    return merged;
  }

  async getById(name: string, lang: Lang): Promise<Command | null> {
    if (lang === Lang.EN) {
      return this.findOne(await this.db.store(Lang.EN), name);
    }
    const zhCmd = await this.findOne(await this.db.store(Lang.ZH), name);
    if (zhCmd !== null) {
      zhCmd.hasChinese = true;
      return zhCmd;
    }
    const enCmd = await this.findOne(await this.db.store(Lang.EN), name);
    if (enCmd !== null) {
      enCmd.hasChinese = false;
    }
    return enCmd;
  }

  // ===== 搜索 =====
  // 全库 LIKE 搜索（轻量列），不再依赖调用方已加载的列表
  async search(keyword: string, lang: Lang, limit: number): Promise<Command[]> {
    const kw = keyword.trim();
    if (kw === '') {
      return [];
    }
    const enStore = await this.db.store(Lang.EN);
    const enList = await this.searchStore(enStore, kw, limit);
    if (lang === Lang.EN) {
      return enList;
    }
    const zhStore = await this.db.store(Lang.ZH);
    const zhList = await this.searchStore(zhStore, kw, limit);
    const zhMap = new Map<string, Command>();
    for (const c of zhList) {
      zhMap.set(c.id, c);
    }
    const merged: Command[] = [];
    for (const enCmd of enList) {
      const zhCmd = zhMap.get(enCmd.id);
      if (zhCmd !== undefined) {
        zhCmd.hasChinese = true;
        // 同上：分类以英文主库为准
        zhCmd.category = enCmd.category;
        zhCmd.categoryL2 = enCmd.categoryL2;
        zhCmd.categoryL3 = enCmd.categoryL3;
        merged.push(zhCmd);
      } else {
        enCmd.hasChinese = false;
        merged.push(enCmd);
      }
    }
    return merged;
  }

  // 相关性排序：精确匹配 > id 前缀 > name 前缀 > 其他子串，同级按名称排序
  private async searchStore(store: relationalStore.RdbStore, kw: string, limit: number): Promise<Command[]> {
    const like = `%${kw}%`;
    const prefix = `${kw}%`;
    const sql: string = 'SELECT id, name, tagline, packages_updated, category, category_l2, category_l3 FROM commands ' +
      'WHERE id LIKE ?1 OR name LIKE ?1 OR tagline LIKE ?1 ' +
      'ORDER BY CASE WHEN id = ?2 THEN 0 WHEN id LIKE ?3 THEN 1 WHEN name LIKE ?3 THEN 2 ELSE 3 END, name ASC ' +
      'LIMIT ?4';
    const args: relationalStore.ValueType[] = [like, kw, prefix, limit];
    const rs = await store.querySql(sql, args);
    const list: Command[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToLightCommand(rs));
    }
    rs.close();
    return list;
  }

  // ===== 推荐：按给定命令名集合批量查询（只取常用命令，避免加载全库） =====
  async listByNames(names: string[], lang: Lang): Promise<Command[]> {
    if (names.length === 0) {
      return [];
    }
    const enStore = await this.db.store(Lang.EN);
    const enList = await this.queryByIds(enStore, names);
    if (lang === Lang.EN) {
      return enList;
    }
    const zhStore = await this.db.store(Lang.ZH);
    const zhList = await this.queryByIds(zhStore, names);
    const zhMap = new Map<string, Command>();
    for (const c of zhList) {
      zhMap.set(c.id, c);
    }
    const merged: Command[] = [];
    for (const enCmd of enList) {
      const zhCmd = zhMap.get(enCmd.id);
      if (zhCmd !== undefined) {
        zhCmd.hasChinese = true;
        zhCmd.category = enCmd.category;
        zhCmd.categoryL2 = enCmd.categoryL2;
        zhCmd.categoryL3 = enCmd.categoryL3;
        merged.push(zhCmd);
      } else {
        enCmd.hasChinese = false;
        merged.push(enCmd);
      }
    }
    return merged;
  }

  private async queryByIds(store: relationalStore.RdbStore, names: string[]): Promise<Command[]> {
    const parts: string[] = [];
    for (let i = 0; i < names.length; i++) {
      parts.push(`?${i + 1}`);
    }
    const sql: string = 'SELECT id, name, tagline, packages_updated, category, category_l2, category_l3 ' +
      `FROM commands WHERE id IN (${parts.join(',')})`;
    const args: relationalStore.ValueType[] = [];
    for (const n of names) {
      args.push(n);
    }
    const rs = await store.querySql(sql, args);
    const list: Command[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToLightCommand(rs));
    }
    rs.close();
    return list;
  }

  // ===== 分类（三级：一级分类 → 二级子分类 → 命令列表） =====
  // 一级分类统计：按预定义顺序输出，未知分类归入“其他”
  async listCategories(lang: Lang): Promise<CategoryInfo[]> {
    const all = await this.list(lang, 0);
    const countMap = new Map<string, number>();
    let otherCount = 0;

    for (const cmd of all) {
      const raw = cmd.category;
      let known = false;
      for (const meta of CATEGORY_L1_META) {
        if (meta.key !== CATEGORY_OTHER_KEY && meta.key === raw) {
          const prev = countMap.get(raw);
          countMap.set(raw, prev === undefined ? 1 : prev + 1);
          known = true;
          break;
        }
      }
      if (!known) {
        otherCount++;
      }
    }

    const result: CategoryInfo[] = [];
    for (const meta of CATEGORY_L1_META) {
      if (meta.key === CATEGORY_OTHER_KEY) {
        continue;
      }
      const v = countMap.get(meta.key);
      const count = v === undefined ? 0 : v;
      if (count > 0) {
        const info: CategoryInfo = {
          key: meta.key, nameZh: meta.nameZh, nameEn: meta.nameEn,
          count: count, iconText: meta.iconText
        };
        result.push(info);
      }
    }
    if (otherCount > 0) {
      const other: CategoryInfo = {
        key: CATEGORY_OTHER_KEY, nameZh: '其他', nameEn: 'Uncategorized',
        count: otherCount, iconText: '其'
      };
      result.push(other);
    }
    return result;
  }

  // 二级子分类统计：按 category_l3 编码序（即元数据表序）输出
  async listSubcategories(l1Key: string, lang: Lang): Promise<SubcategoryInfo[]> {
    const all = await this.list(lang, 0);
    const countMap = new Map<string, number>();
    for (const cmd of all) {
      if (cmd.category !== l1Key || cmd.categoryL2 === '') {
        continue;
      }
      const prev = countMap.get(cmd.categoryL2);
      countMap.set(cmd.categoryL2, prev === undefined ? 1 : prev + 1);
    }

    const result: SubcategoryInfo[] = [];
    for (const meta of SUBCATEGORY_META) {
      const v = countMap.get(meta.key);
      if (v !== undefined) {
        const info: SubcategoryInfo = {
          key: meta.key, nameZh: meta.nameZh, nameEn: meta.nameEn, count: v
        };
        result.push(info);
        countMap.delete(meta.key);
      }
    }
    // 元数据表未覆盖的子分类按原文名追加在末尾，保证不丢数据
    const rest: string[] = [];
    countMap.forEach((count: number, key: string) => {
      rest.push(key);
    });
    rest.sort();
    for (const key of rest) {
      const v = countMap.get(key);
      const info: SubcategoryInfo = {
        key: key, nameZh: key, nameEn: key, count: v === undefined ? 0 : v
      };
      result.push(info);
    }
    return result;
  }

  // l2Key 为空串时返回该一级分类下全部命令
  async listBySubcategory(l1Key: string, l2Key: string, lang: Lang): Promise<Command[]> {
    const all = await this.list(lang, 0);
    const result: Command[] = [];
    for (const cmd of all) {
      if (cmd.category !== l1Key) {
        continue;
      }
      if (l2Key !== '' && cmd.categoryL2 !== l2Key) {
        continue;
      }
      result.push(cmd);
    }
    return result;
  }

  // ===== 收藏 =====
  async listFavorites(lang: Lang): Promise<Command[]> {
    const names = await UserStore.instance.listFavoriteNames();
    const result: Command[] = [];
    for (const name of names) {
      const cmd = await this.getById(name, lang);
      if (cmd !== null) {
        result.push(cmd);
      }
    }
    return result;
  }

  async addFavorite(name: string): Promise<void> {
    await UserStore.instance.addFavorite(name);
  }

  async removeFavorite(name: string): Promise<void> {
    await UserStore.instance.removeFavorite(name);
  }

  async isFavorite(name: string): Promise<boolean> {
    return UserStore.instance.isFavorite(name);
  }

  // ===== 搜索历史 =====
  async addHistory(keyword: string): Promise<void> {
    await UserStore.instance.addHistory(keyword);
  }

  async listHistory(limit: number): Promise<string[]> {
    return UserStore.instance.listHistory(limit);
  }

  async clearHistory(): Promise<void> {
    await UserStore.instance.clearHistory();
  }

  // ===== 内部 =====
  // 列表场景只查轻量列，避免逐行解析大 JSON 阻塞主线程
  private static readonly LIST_COLUMNS: string[] =
    ['id', 'name', 'tagline', 'packages_updated', 'category', 'category_l2', 'category_l3'];

  private async loadAll(store: relationalStore.RdbStore, limit: number): Promise<Command[]> {
    const predicates = new relationalStore.RdbPredicates('commands');
    predicates.orderByAsc('name');
    if (limit > 0) {
      predicates.limitAs(limit);
    }
    const rs = await store.query(predicates, CommandRepository.LIST_COLUMNS);
    const list: Command[] = [];
    while (rs.goToNextRow()) {
      list.push(this.rowToLightCommand(rs));
    }
    rs.close();
    return list;
  }

  private async loadMap(store: relationalStore.RdbStore): Promise<Map<string, Command>> {
    const predicates = new relationalStore.RdbPredicates('commands');
    const rs = await store.query(predicates, CommandRepository.LIST_COLUMNS);
    const map = new Map<string, Command>();
    while (rs.goToNextRow()) {
      const cmd = this.rowToLightCommand(rs);
      map.set(cmd.id, cmd);
    }
    rs.close();
    return map;
  }

  private async findOne(store: relationalStore.RdbStore, name: string): Promise<Command | null> {
    const predicates = new relationalStore.RdbPredicates('commands');
    predicates.equalTo('id', name);
    const rs = await store.query(predicates);
    if (rs.goToFirstRow()) {
      const cmd = this.rowToCommand(rs);
      rs.close();
      return cmd;
    }
    rs.close();
    return null;
  }

  private rowToCommand(rs: relationalStore.ResultSet): Command {
    return {
      id: rs.getString(rs.getColumnIndex('id')),
      name: rs.getString(rs.getColumnIndex('name')),
      tagline: rs.getString(rs.getColumnIndex('tagline')),
      synopsis: rs.getString(rs.getColumnIndex('synopsis')),
      description: rs.getString(rs.getColumnIndex('description')),
      tldr: JSON.parse(rs.getString(rs.getColumnIndex('tldr'))) as TldrItem[],
      parameters: JSON.parse(rs.getString(rs.getColumnIndex('parameters'))) as CommandParam[],
      exitStatus: JSON.parse(rs.getString(rs.getColumnIndex('exit_status'))) as ExitStatus[],
      files: JSON.parse(rs.getString(rs.getColumnIndex('files'))) as FileRef[],
      caveats: rs.getString(rs.getColumnIndex('caveats')),
      history: rs.getString(rs.getColumnIndex('history')),
      install: JSON.parse(rs.getString(rs.getColumnIndex('install'))) as InstallItem[],
      seeAlso: JSON.parse(rs.getString(rs.getColumnIndex('see_also'))) as SeeAlso[],
      packagesUpdated: rs.getString(rs.getColumnIndex('packages_updated')),
      category: rs.getString(rs.getColumnIndex('category')),
      categoryL2: rs.getString(rs.getColumnIndex('category_l2')),
      categoryL3: rs.getString(rs.getColumnIndex('category_l3')),
      hasChinese: true
    };
  }

  // 轻量行：列表渲染够用，大 JSON 字段留空（详情页按 id 另查全量）
  private rowToLightCommand(rs: relationalStore.ResultSet): Command {
    return {
      id: rs.getString(rs.getColumnIndex('id')),
      name: rs.getString(rs.getColumnIndex('name')),
      tagline: rs.getString(rs.getColumnIndex('tagline')),
      synopsis: '',
      description: '',
      tldr: [],
      parameters: [],
      exitStatus: [],
      files: [],
      caveats: '',
      history: '',
      install: [],
      seeAlso: [],
      packagesUpdated: rs.getString(rs.getColumnIndex('packages_updated')),
      category: rs.getString(rs.getColumnIndex('category')),
      categoryL2: rs.getString(rs.getColumnIndex('category_l2')),
      categoryL3: rs.getString(rs.getColumnIndex('category_l3')),
      hasChinese: true
    };
  }
}