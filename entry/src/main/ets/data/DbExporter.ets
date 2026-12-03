import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import { PldbRepository } from './PldbRepository';
import {
  PldbRawRecord, pldbRawParse, pldbStr, pldbNum, pldbBool, pldbFeatureList, mergePldbRaw
} from '../model/Pldb';
import { TldrItem, CommandParam, ExitStatus, FileRef, InstallItem, SeeAlso } from '../model/Command';

export enum ExportFormat {
  JSON = 0,
  MD = 1,
  SQL = 2
}

export enum ExportLang {
  ZH = 0,
  EN = 1,
  BOTH = 2
}

export interface ExportResult {
  uri: string;
  bytes: number;
  count: number;
  database: string;   // 'commands' | 'pldb'
}

// 数据行：JSON 列保留原始 JSON 字符串，避免整库解析驻留内存
class CommandRow {
  id: string = '';
  name: string = '';
  tagline: string = '';
  synopsis: string = '';
  description: string = '';
  tldrJson: string = '';
  parametersJson: string = '';
  exitStatusJson: string = '';
  filesJson: string = '';
  caveats: string = '';
  history: string = '';
  installJson: string = '';
  seeAlsoJson: string = '';
  packagesUpdated: string = '';
  category: string = '';
  categoryL2: string = '';
  categoryL3: string = '';
}

// 百科导出行：字段从 raw JSON 派生（中文导出时为合并中文翻译后的记录）
class PldbRow {
  id: string = '';
  name: string = '';
  tag: string = '';
  appeared: number = 0;
  creators: string = '';
  country: string = '';
  rank: number = 0;
  score: number = 0;
  isLanguage: boolean = true;
  aka: string = '';
  summary: string = '';
  stars: number = 0;
  users: number = 0;
  jobs: number = 0;
  books: number = 0;
  features: string[] = [];
  raw: string = '';
}

// 缓存一行的列下标，避免逐列 getColumnIndex
class CommandRowCols {
  id: number = 0;
  name: number = 0;
  tagline: number = 0;
  synopsis: number = 0;
  description: number = 0;
  tldr: number = 0;
  parameters: number = 0;
  exitStatus: number = 0;
  files: number = 0;
  caveats: number = 0;
  history: number = 0;
  install: number = 0;
  seeAlso: number = 0;
  packagesUpdated: number = 0;
  category: number = 0;
  categoryL2: number = 0;
  categoryL3: number = 0;

  constructor(rs: relationalStore.ResultSet) {
    this.id = rs.getColumnIndex('id');
    this.name = rs.getColumnIndex('name');
    this.tagline = rs.getColumnIndex('tagline');
    this.synopsis = rs.getColumnIndex('synopsis');
    this.description = rs.getColumnIndex('description');
    this.tldr = rs.getColumnIndex('tldr');
    this.parameters = rs.getColumnIndex('parameters');
    this.exitStatus = rs.getColumnIndex('exit_status');
    this.files = rs.getColumnIndex('files');
    this.caveats = rs.getColumnIndex('caveats');
    this.history = rs.getColumnIndex('history');
    this.install = rs.getColumnIndex('install');
    this.seeAlso = rs.getColumnIndex('see_also');
    this.packagesUpdated = rs.getColumnIndex('packages_updated');
    this.category = rs.getColumnIndex('category');
    this.categoryL2 = rs.getColumnIndex('category_l2');
    this.categoryL3 = rs.getColumnIndex('category_l3');
  }
}

// 分块写文件：攒够一块再落盘，避免为每条命令做一次系统调用
class ChunkFileWriter {
  private fd: number;
  private buf: string = '';
  bytes: number = 0;

  constructor(file: fileIo.File) {
    this.fd = file.fd;
  }

  write(chunk: string): void {
    this.buf += chunk;
    if (this.buf.length >= DbExporter.BUFFER_LIMIT) {
      this.flush();
    }
  }

  flush(): void {
    if (this.buf.length === 0) {
      return;
    }
    this.bytes += fileIo.writeSync(this.fd, this.buf);
    this.buf = '';
  }
}

/**
 * 数据库导出：命令库 / 百科库可分别勾选，JSON / Markdown / SQL 三种格式，
 * 中文 / 英文 / 双语三种语言组合，通过一次保存选择器写出全部文件。
 *
 * - 命令库始终以英文主库为完整命令集基准；导出中文时逐行优先取中文库同 id 记录，无翻译回退英文；
 * - 百科库（PLDB）同样以英文库为完整条目基准；导出中文时逐条合并中文翻译记录；
 * - 文件通过系统保存选择器写入用户选定位置，无需任何权限；
 * - 全程流式分块写出，不把整库内容拼进单个字符串。
 */
export class DbExporter {
  static readonly BUFFER_LIMIT: number = 512 * 1024;
  private static readonly YIELD_EVERY: number = 24;
  private static readonly COLUMNS: string[] = [
    'id', 'name', 'tagline', 'synopsis', 'description', 'tldr', 'parameters',
    'exit_status', 'files', 'caveats', 'history', 'install', 'see_also',
    'packages_updated', 'category', 'category_l2', 'category_l3'
  ];
  private static readonly SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS commands (\n' +
    '  id TEXT PRIMARY KEY,\n' +
    '  name TEXT NOT NULL,\n' +
    '  tagline TEXT NOT NULL,\n' +
    '  synopsis TEXT,\n' +
    '  description TEXT,\n' +
    '  tldr TEXT,\n' +
    '  parameters TEXT,\n' +
    '  exit_status TEXT,\n' +
    '  files TEXT,\n' +
    '  caveats TEXT,\n' +
    '  history TEXT,\n' +
    '  install TEXT,\n' +
    '  see_also TEXT,\n' +
    '  packages_updated TEXT,\n' +
    '  category TEXT,\n' +
    '  category_l2 TEXT,\n' +
    '  category_l3 TEXT\n' +
    ');';
  private static readonly PLDB_SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS languages (\n' +
    '  id TEXT PRIMARY KEY,\n' +
    '  name TEXT NOT NULL,\n' +
    '  appeared INTEGER NOT NULL DEFAULT 0,\n' +
    '  creators TEXT NOT NULL DEFAULT \'\',\n' +
    '  country TEXT NOT NULL DEFAULT \'\',\n' +
    '  rank INTEGER NOT NULL DEFAULT 0,\n' +
    '  pldb_score INTEGER NOT NULL DEFAULT 0,\n' +
    '  primary_tag TEXT NOT NULL DEFAULT \'\',\n' +
    '  is_language INTEGER NOT NULL DEFAULT 1,\n' +
    '  aka TEXT NOT NULL DEFAULT \'\',\n' +
    '  summary TEXT NOT NULL DEFAULT \'\',\n' +
    '  stars INTEGER NOT NULL DEFAULT 0,\n' +
    '  users_estimate INTEGER NOT NULL DEFAULT 0,\n' +
    '  jobs_estimate INTEGER NOT NULL DEFAULT 0,\n' +
    '  book_count INTEGER NOT NULL DEFAULT 0,\n' +
    '  raw TEXT NOT NULL DEFAULT \'\'\n' +
    ');';

  static async exportDatabases(
    context: common.Context,
    exportCommandsDb: boolean,
    exportPldbDb: boolean,
    exportLang: ExportLang,
    format: ExportFormat
  ): Promise<ExportResult[] | null> {
    const langTargets: Lang[] = exportLang === ExportLang.ZH ? [Lang.ZH]
      : (exportLang === ExportLang.EN ? [Lang.EN] : [Lang.EN, Lang.ZH]);
    const ext: string = format === ExportFormat.JSON ? 'json'
      : (format === ExportFormat.MD ? 'md' : 'sql');

    // 文件顺序：先命令库后百科库，各自按语言顺序，与保存选择器一一对应
    const fileNames: string[] = [];
    if (exportCommandsDb) {
      for (const l of langTargets) {
        fileNames.push(`termpedia-commands-${l === Lang.ZH ? 'zh' : 'en'}.${ext}`);
      }
    }
    if (exportPldbDb) {
      for (const l of langTargets) {
        fileNames.push(`termpedia-pldb-${l === Lang.ZH ? 'zh' : 'en'}.${ext}`);
      }
    }
    if (fileNames.length === 0) {
      return null;
    }

    // 用户选择保存位置；取消（抛错或返回空）时静默返回 null
    const savePicker = new picker.DocumentViewPicker(context);
    const saveOpt = new picker.DocumentSaveOptions();
    saveOpt.newFileNames = fileNames;
    saveOpt.fileSuffixChoices = ['.' + ext];
    let uris: Array<string> = [];
    try {
      uris = await savePicker.save(saveOpt);
    } catch (err) {
      return null;
    }
    if (uris.length < fileNames.length) {
      return null;
    }

    const results: ExportResult[] = [];
    let index = 0;
    if (exportCommandsDb) {
      const db = DbHelper.instance;
      const enStore = await db.store(Lang.EN);
      const zhStore = exportLang === ExportLang.EN ? null : await db.store(Lang.ZH);
      for (const target of langTargets) {
        results.push(await DbExporter.exportFile(uris[index], target, format, enStore, zhStore, 'commands'));
        index++;
      }
    }
    if (exportPldbDb) {
      for (const target of langTargets) {
        results.push(await DbExporter.exportPldbFile(uris[index], target, format));
        index++;
      }
    }
    return results;
  }

  private static async exportFile(
    uri: string,
    target: Lang,
    format: ExportFormat,
    enStore: relationalStore.RdbStore,
    zhStore: relationalStore.RdbStore | null,
    database: string
  ): Promise<ExportResult> {
    const total = await DbExporter.countRows(enStore, 'commands');
    const predicates = new relationalStore.RdbPredicates('commands');
    predicates.orderByAsc('name');
    const rs = await enStore.query(predicates, DbExporter.COLUMNS);
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const writer = new ChunkFileWriter(file);
    let count = 0;
    try {
      writer.write(DbExporter.header(target, format, total));
      const cols = new CommandRowCols(rs);
      let first = true;
      while (rs.goToNextRow()) {
        let row = DbExporter.readRow(rs, cols);
        if (target === Lang.ZH && zhStore !== null) {
          const zhRow = await DbExporter.findById(zhStore, row.id);
          if (zhRow !== null) {
            row = zhRow;
          }
        }
        if (format === ExportFormat.JSON) {
          if (!first) {
            writer.write(',\n');
          }
          writer.write(DbExporter.jsonRow(row));
        } else if (format === ExportFormat.MD) {
          if (!first) {
            writer.write('\n---\n\n');
          }
          writer.write(DbExporter.mdRow(row));
        } else {
          writer.write(DbExporter.sqlRow(row));
        }
        first = false;
        count++;
        // 定期让出一帧保持界面可响应
        if (count % DbExporter.YIELD_EVERY === 0) {
          await DbExporter.yieldFrame();
        }
      }
      writer.write(DbExporter.footer(format));
      writer.flush();
    } finally {
      rs.close();
      fileIo.closeSync(file);
    }
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: database };
    return result;
  }

  // ===== 百科库（PLDB）导出 =====

  // 以英文库为完整条目基准，中文导出时逐条合并中文翻译记录（无翻译回退英文）
  private static async exportPldbFile(
    uri: string,
    target: Lang,
    format: ExportFormat
  ): Promise<ExportResult> {
    const enStore: relationalStore.RdbStore | null =
      await PldbRepository.instance.getExportStore(Lang.EN);
    const zhStore: relationalStore.RdbStore | null = target === Lang.ZH
      ? await PldbRepository.instance.getExportStore(Lang.ZH)
      : null;
    if (enStore === null) {
      throw new Error('pldb store unavailable');
    }
    const total: number = await DbExporter.countRows(enStore, 'languages');
    const zhRawMap: Map<string, string> | null = zhStore !== null
      ? await DbExporter.pldbRawMap(zhStore)
      : null;

    const predicates = new relationalStore.RdbPredicates('languages');
    predicates.orderByAsc('name');
    const rs = await enStore.query(predicates, ['id', 'raw']);
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const writer = new ChunkFileWriter(file);
    let count = 0;
    try {
      writer.write(DbExporter.pldbHeader(target, format, total));
      let first = true;
      while (rs.goToNextRow()) {
        const id: string = rs.getString(rs.getColumnIndex('id'));
        const enRaw: string = rs.getString(rs.getColumnIndex('raw'));
        let rawText: string = enRaw;
        if (zhRawMap !== null) {
          const zhRaw: string | undefined = zhRawMap.get(id);
          if (zhRaw !== undefined && zhRaw !== '') {
            rawText = mergePldbRaw(zhRaw, enRaw);
          }
        }
        const rec: PldbRawRecord | null = pldbRawParse(rawText);
        if (rec === null) {
          continue;
        }
        const row: PldbRow = DbExporter.pldbRow(rec, rawText);
        if (format === ExportFormat.JSON) {
          if (!first) {
            writer.write(',\n');
          }
          writer.write(row.raw);
        } else if (format === ExportFormat.MD) {
          if (!first) {
            writer.write('\n---\n\n');
          }
          writer.write(DbExporter.pldbMdRow(row, target));
        } else {
          writer.write(DbExporter.pldbSqlRow(row));
        }
        first = false;
        count++;
        // 定期让出一帧保持界面可响应
        if (count % DbExporter.YIELD_EVERY === 0) {
          await DbExporter.yieldFrame();
        }
      }
      writer.write(DbExporter.footer(format));
      writer.flush();
    } finally {
      rs.close();
      fileIo.closeSync(file);
    }
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: 'pldb' };
    return result;
  }

  // 从 raw JSON 派生导出行字段
  private static pldbRow(rec: PldbRawRecord, rawText: string): PldbRow {
    const r: PldbRow = new PldbRow();
    r.id = pldbStr(rec, 'id');
    r.name = pldbStr(rec, 'name');
    if (r.name === '') {
      r.name = r.id;
    }
    r.tag = pldbStr(rec, 'primaryTag');
    r.appeared = pldbNum(rec, 'appeared');
    r.creators = pldbStr(rec, 'creators');
    r.country = pldbStr(rec, 'country');
    r.rank = pldbNum(rec, 'rank');
    r.score = pldbNum(rec, 'pldbScore');
    r.isLanguage = pldbBool(rec, 'isLanguage');
    r.aka = pldbStr(rec, 'aka');
    r.summary = pldbStr(rec, 'githubRepo_description');
    if (r.summary === '') {
      r.summary = pldbStr(rec, 'wikipedia_summary');
    }
    r.stars = pldbNum(rec, 'githubRepo_stars');
    r.users = pldbNum(rec, 'numberOfUsersEstimate');
    r.jobs = pldbNum(rec, 'numberOfJobsEstimate');
    r.books = pldbNum(rec, 'bookCount');
    r.features = pldbFeatureList(rec);
    r.raw = rawText;
    return r;
  }

  private static pldbHeader(lang: Lang, format: ExportFormat, count: number): string {
    const langNote = lang === Lang.ZH
      ? '语言：zh（无翻译的条目回退英文）'
      : 'Language: en';
    if (format === ExportFormat.JSON) {
      return '[\n';
    }
    if (format === ExportFormat.MD) {
      return '# 令典 Termpedia 百科库（PLDB）\n\n> ' + langNote + ' · 共 ' + count + ' 个条目\n\n';
    }
    return '-- 令典 Termpedia 百科库导出（SQLite 兼容）\n-- ' + langNote
      + ' · 共 ' + count + ' 个条目\n\nBEGIN TRANSACTION;\n' + DbExporter.PLDB_SQL_SCHEMA + '\n';
  }

  private static pldbSqlRow(r: PldbRow): string {
    return 'INSERT INTO languages (id,name,appeared,creators,country,rank,pldb_score,primary_tag,' +
      'is_language,aka,summary,stars,users_estimate,jobs_estimate,book_count,raw) VALUES (' +
      DbExporter.sqlStr(r.id) + ',' +
      DbExporter.sqlStr(r.name) + ',' +
      `${r.appeared},` +
      DbExporter.sqlStr(r.creators) + ',' +
      DbExporter.sqlStr(r.country) + ',' +
      `${r.rank},` +
      `${r.score},` +
      DbExporter.sqlStr(r.tag) + ',' +
      (r.isLanguage ? '1' : '0') + ',' +
      DbExporter.sqlStr(r.aka) + ',' +
      DbExporter.sqlStr(r.summary) + ',' +
      `${r.stars},` +
      `${r.users},` +
      `${r.jobs},` +
      `${r.books},` +
      DbExporter.sqlStr(r.raw) + ');\n';
  }

  private static pldbMdRow(r: PldbRow, lang: Lang): string {
    const zh: boolean = lang === Lang.ZH;
    const parts: string[] = [];
    parts.push('## ' + r.name + '\n');
    const metaParts: string[] = [];
    if (r.tag !== '') {
      metaParts.push(r.tag);
    }
    if (r.appeared > 0) {
      metaParts.push(`${r.appeared}`);
    }
    if (r.creators !== '') {
      metaParts.push(r.creators);
    }
    if (metaParts.length > 0) {
      parts.push('> ' + metaParts.join(' · ') + '\n');
    }
    const facts: string[] = [];
    if (r.aka !== '') {
      facts.push('- ' + (zh ? '别名' : 'Aliases') + ': ' + r.aka);
    }
    if (r.country !== '') {
      facts.push('- ' + (zh ? '国家/地区' : 'Country') + ': ' + r.country);
    }
    if (r.stars > 0) {
      facts.push('- GitHub Stars: ' + `${r.stars}`);
    }
    if (r.users > 0) {
      facts.push('- ' + (zh ? '用户估计' : 'User estimate') + ': ' + `${r.users}`);
    }
    if (r.jobs > 0) {
      facts.push('- ' + (zh ? '岗位估计' : 'Job estimate') + ': ' + `${r.jobs}`);
    }
    if (r.books > 0) {
      facts.push('- ' + (zh ? '书籍' : 'Books') + ': ' + `${r.books}`);
    }
    if (facts.length > 0) {
      parts.push('\n' + facts.join('\n') + '\n');
    }
    if (r.summary !== '') {
      parts.push('\n' + r.summary + '\n');
    }
    if (r.features.length > 0) {
      parts.push('\n**' + (zh ? '语言特性' : 'Features') + '**: '
        + r.features.join(zh ? '、' : ', ') + '\n');
    }
    return parts.join('');
  }

  private static async pldbRawMap(store: relationalStore.RdbStore): Promise<Map<string, string>> {
    const map: Map<string, string> = new Map<string, string>();
    const rs = await store.querySql('SELECT id, raw FROM languages');
    while (rs.goToNextRow()) {
      map.set(rs.getString(0), rs.getString(1));
    }
    rs.close();
    return map;
  }

  // ===== 格式化 =====

  // JSON 结构与 RawCommand 一致，可直接被本项目或其他工具导入
  private static jsonRow(r: CommandRow): string {
    return '{"id":' + JSON.stringify(r.id) +
      ',"name":' + JSON.stringify(r.name) +
      ',"tagline":' + JSON.stringify(r.tagline) +
      ',"synopsis":' + JSON.stringify(r.synopsis) +
      ',"description":' + JSON.stringify(r.description) +
      ',"tldr":' + DbExporter.rawJsonArray(r.tldrJson) +
      ',"parameters":' + DbExporter.rawJsonArray(r.parametersJson) +
      ',"exitStatus":' + DbExporter.rawJsonArray(r.exitStatusJson) +
      ',"files":' + DbExporter.rawJsonArray(r.filesJson) +
      ',"caveats":' + JSON.stringify(r.caveats) +
      ',"history":' + JSON.stringify(r.history) +
      ',"install":' + DbExporter.rawJsonArray(r.installJson) +
      ',"seeAlso":' + DbExporter.rawJsonArray(r.seeAlsoJson) +
      ',"packagesUpdated":' + JSON.stringify(r.packagesUpdated) +
      ',"category":' + JSON.stringify(r.category) +
      ',"category_l2":' + JSON.stringify(r.categoryL2) +
      ',"category_l3":' + JSON.stringify(r.categoryL3) +
      '}';
  }

  private static sqlRow(r: CommandRow): string {
    return 'INSERT INTO commands (id,name,tagline,synopsis,description,tldr,parameters,exit_status,' +
      'files,caveats,history,install,see_also,packages_updated,category,category_l2,category_l3) VALUES (' +
      DbExporter.sqlStr(r.id) + ',' +
      DbExporter.sqlStr(r.name) + ',' +
      DbExporter.sqlStr(r.tagline) + ',' +
      DbExporter.sqlStr(r.synopsis) + ',' +
      DbExporter.sqlStr(r.description) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.tldrJson)) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.parametersJson)) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.exitStatusJson)) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.filesJson)) + ',' +
      DbExporter.sqlStr(r.caveats) + ',' +
      DbExporter.sqlStr(r.history) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.installJson)) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.seeAlsoJson)) + ',' +
      DbExporter.sqlStr(r.packagesUpdated) + ',' +
      DbExporter.sqlStr(r.category) + ',' +
      DbExporter.sqlStr(r.categoryL2) + ',' +
      DbExporter.sqlStr(r.categoryL3) + ');\n';
  }

  private static mdRow(r: CommandRow): string {
    const tldr: TldrItem[] = JSON.parse(DbExporter.rawJsonArray(r.tldrJson)) as TldrItem[];
    const params: CommandParam[] = JSON.parse(DbExporter.rawJsonArray(r.parametersJson)) as CommandParam[];
    const exits: ExitStatus[] = JSON.parse(DbExporter.rawJsonArray(r.exitStatusJson)) as ExitStatus[];
    const files: FileRef[] = JSON.parse(DbExporter.rawJsonArray(r.filesJson)) as FileRef[];
    const install: InstallItem[] = JSON.parse(DbExporter.rawJsonArray(r.installJson)) as InstallItem[];
    const seeAlso: SeeAlso[] = JSON.parse(DbExporter.rawJsonArray(r.seeAlsoJson)) as SeeAlso[];

    const parts: string[] = [];
    parts.push('## ' + r.name + '\n');
    if (r.tagline !== '') {
      parts.push(r.tagline + '\n');
    }
    const cats: string[] = [];
    if (r.category !== '') {
      cats.push(r.category);
    }
    if (r.categoryL2 !== '') {
      cats.push(r.categoryL2);
    }
    if (r.categoryL3 !== '') {
      cats.push(r.categoryL3);
    }
    if (cats.length > 0) {
      parts.push('> ' + cats.join(' / ') + '\n');
    }
    if (r.description !== '') {
      parts.push('### 描述\n\n' + r.description + '\n');
    }
    if (r.synopsis !== '') {
      parts.push('### 用法\n\n```text\n' + r.synopsis + '\n```\n');
    }
    if (tldr.length > 0) {
      parts.push('### 示例\n');
      for (let i = 0; i < tldr.length; i++) {
        if (tldr[i].title !== '') {
          parts.push('\n**' + tldr[i].title + '**\n');
        }
        parts.push('\n```text\n' + tldr[i].code + '\n```\n');
      }
    }
    if (params.length > 0) {
      parts.push('\n### 参数\n\n| 参数 | 说明 |\n| --- | --- |\n');
      for (let i = 0; i < params.length; i++) {
        parts.push('| `' + DbExporter.mdCell(params[i].flag) + '` | '
          + DbExporter.mdCell(params[i].description) + ' |\n');
      }
    }
    if (exits.length > 0) {
      parts.push('\n### 退出状态\n\n| 代码 | 说明 |\n| --- | --- |\n');
      for (let i = 0; i < exits.length; i++) {
        parts.push('| ' + DbExporter.mdCell(exits[i].code) + ' | '
          + DbExporter.mdCell(exits[i].description) + ' |\n');
      }
    }
    if (files.length > 0) {
      parts.push('\n### 相关文件\n\n| 文件 | 说明 |\n| --- | --- |\n');
      for (let i = 0; i < files.length; i++) {
        parts.push('| `' + DbExporter.mdCell(files[i].path) + '` | '
          + DbExporter.mdCell(files[i].description) + ' |\n');
      }
    }
    if (install.length > 0) {
      parts.push('\n### 安装\n');
      for (let i = 0; i < install.length; i++) {
        parts.push('- **' + install[i].manager + '**: `' + install[i].command + '`\n');
      }
    }
    if (seeAlso.length > 0) {
      parts.push('\n### 参见\n');
      for (let i = 0; i < seeAlso.length; i++) {
        if (seeAlso[i].href !== '') {
          parts.push('- [' + seeAlso[i].name + '](' + seeAlso[i].href + ')'
            + (seeAlso[i].section !== '' ? '（' + seeAlso[i].section + '）' : '') + '\n');
        } else {
          parts.push('- ' + seeAlso[i].name
            + (seeAlso[i].section !== '' ? '（' + seeAlso[i].section + '）' : '') + '\n');
        }
      }
    }
    if (r.caveats !== '') {
      parts.push('\n### 注意\n\n' + r.caveats + '\n');
    }
    if (r.history !== '') {
      parts.push('\n### 历史\n\n' + r.history + '\n');
    }
    return parts.join('');
  }

  // ===== 头尾与辅助 =====

  private static header(lang: Lang, format: ExportFormat, count: number): string {
    const langNote = lang === Lang.ZH
      ? '语言：zh（无中文翻译的命令回退英文）'
      : 'Language: en';
    if (format === ExportFormat.JSON) {
      return '[\n';
    }
    if (format === ExportFormat.MD) {
      return '# 令典 Termpedia 命令库\n\n> ' + langNote + ' · 共 ' + count + ' 条命令\n\n';
    }
    return '-- 令典 Termpedia 命令库导出（SQLite 兼容）\n-- ' + langNote
      + ' · 共 ' + count + ' 条命令\n\nBEGIN TRANSACTION;\n' + DbExporter.SQL_SCHEMA + '\n';
  }

  private static footer(format: ExportFormat): string {
    if (format === ExportFormat.JSON) {
      return '\n]\n';
    }
    if (format === ExportFormat.SQL) {
      return '\nCOMMIT;\n';
    }
    return '';
  }

  private static mdCell(s: string): string {
    return s.split('\n').join('<br>').split('|').join('\\|');
  }

  private static sqlStr(s: string): string {
    return "'" + s.split("'").join("''") + "'";
  }

  private static rawJsonArray(s: string): string {
    const v = s.trim();
    return v.startsWith('[') ? v : '[]';
  }

  private static async countRows(store: relationalStore.RdbStore, table: string): Promise<number> {
    const rs = await store.querySql(`SELECT COUNT(*) AS c FROM ${table}`);
    let count = 0;
    if (rs.goToFirstRow()) {
      count = rs.getLong(0);
    }
    rs.close();
    return count;
  }

  private static async findById(
    store: relationalStore.RdbStore,
    id: string
  ): Promise<CommandRow | null> {
    const predicates = new relationalStore.RdbPredicates('commands');
    predicates.equalTo('id', id);
    const rs = await store.query(predicates, DbExporter.COLUMNS);
    let row: CommandRow | null = null;
    if (rs.goToFirstRow()) {
      row = DbExporter.readRow(rs, new CommandRowCols(rs));
    }
    rs.close();
    return row;
  }

  private static readRow(rs: relationalStore.ResultSet, c: CommandRowCols): CommandRow {
    const r: CommandRow = new CommandRow();
    r.id = DbExporter.text(rs, c.id);
    r.name = DbExporter.text(rs, c.name);
    r.tagline = DbExporter.text(rs, c.tagline);
    r.synopsis = DbExporter.text(rs, c.synopsis);
    r.description = DbExporter.text(rs, c.description);
    r.tldrJson = DbExporter.text(rs, c.tldr);
    r.parametersJson = DbExporter.text(rs, c.parameters);
    r.exitStatusJson = DbExporter.text(rs, c.exitStatus);
    r.filesJson = DbExporter.text(rs, c.files);
    r.caveats = DbExporter.text(rs, c.caveats);
    r.history = DbExporter.text(rs, c.history);
    r.installJson = DbExporter.text(rs, c.install);
    r.seeAlsoJson = DbExporter.text(rs, c.seeAlso);
    r.packagesUpdated = DbExporter.text(rs, c.packagesUpdated);
    r.category = DbExporter.text(rs, c.category);
    r.categoryL2 = DbExporter.text(rs, c.categoryL2);
    r.categoryL3 = DbExporter.text(rs, c.categoryL3);
    return r;
  }

  private static text(rs: relationalStore.ResultSet, index: number): string {
    return rs.isColumnNull(index) ? '' : rs.getString(index);
  }

  private static async yieldFrame(): Promise<void> {
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, 0);
    });
  }
}
