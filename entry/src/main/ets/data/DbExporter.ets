import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { Lang } from '../common/Theme';
import { DbHelper } from './DbHelper';
import { PldbRepository } from './PldbRepository';
import { parseDocBody } from './DocBodyParser';
import {
  PldbRawRecord, pldbRawParse, pldbStr, pldbNum, pldbBool, pldbFeatureList, mergePldbRaw
} from '../model/Pldb';
import { TldrItem, CommandParam, ExitStatus, FileRef, InstallItem, SeeAlso } from '../model/Command';
import { FastapiBody, FastapiBlock, FastapiSeg } from '../model/Fastapi';
import { OhosDocBody, OhosApi } from '../model/Ohos';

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

// 可导出的数据库（勾选顺序即文件顺序）
export enum ExportDb {
  COMMANDS = 0,
  PLDB = 1,
  OHOS = 2,
  FASTAPI = 3,
  SPRING = 4,
  SPRING_PROPS = 5
}

export interface ExportResult {
  uri: string;
  bytes: number;
  count: number;
  database: string;   // 'commands' | 'pldb' | 'ohos' | 'fastapi' | 'spring' | 'springProps'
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

// FastAPI / Spring 文档页导出行（body 保留原始 JSON 字符串，避免整库解析驻留内存）
class DocPageRow {
  id: string = '';
  section: string = '';
  sectionKey: string = '';
  title: string = '';
  url: string = '';
  pathJson: string = '';
  description: string = '';
  depth: number = 0;
  sortOrder: number = 0;
  blockCount: number = 0;
  hasError: number = 0;
  body: string = '';
}

// OpenHarmony 文档导出行
class OhosRow {
  id: string = '';
  kit: string = '';
  kitName: string = '';
  kitDisplay: string = '';
  subsystem: string = '';
  title: string = '';
  category: string = '';
  fileType: string = '';
  filePrefix: string = '';
  isSystemApi: number = 0;
  isDeprecated: number = 0;
  description: string = '';
  importStmt: string = '';
  apiCount: number = 0;
  errorCodeCount: number = 0;
  sectionCount: number = 0;
  body: string = '';
}

// Spring Boot 配置属性行
class PropRow {
  name: string = '';
  description: string = '';
  defaultValue: string = '';
  category: string = '';
  sortOrder: number = 0;
}

// FastAPI / Spring 文档库差异描述（两库表结构同构，仅 spring 多 section_key/has_error）
class DocLibSpec {
  readonly pagesTable: string;
  readonly bodyTable: string;
  readonly bodyIdCol: string;
  readonly hasSectionKey: boolean;
  readonly dbName: string;
  readonly zhTitle: string;
  readonly enTitle: string;
  readonly pagesSqlSchema: string;

  constructor(pagesTable: string, bodyTable: string, bodyIdCol: string,
    hasSectionKey: boolean, dbName: string, zhTitle: string, enTitle: string,
    pagesSqlSchema: string) {
    this.pagesTable = pagesTable;
    this.bodyTable = bodyTable;
    this.bodyIdCol = bodyIdCol;
    this.hasSectionKey = hasSectionKey;
    this.dbName = dbName;
    this.zhTitle = zhTitle;
    this.enTitle = enTitle;
    this.pagesSqlSchema = pagesSqlSchema;
  }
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
 * 数据库导出：命令 / 百科 / OpenHarmony 文档 / FastAPI 文档 / Spring 文档 /
 * Spring 属性表可任意勾选，JSON / Markdown / SQL 三种格式，
 * 中文 / 英文 / 双语三种语言组合，通过一次保存选择器写出全部文件。
 *
 * - 命令库始终以英文主库为完整命令集基准；导出中文时逐行优先取中文库同 id 记录，无翻译回退英文；
 * - 百科库（PLDB）同样以英文库为完整条目基准；导出中文时逐条合并中文翻译记录；
 * - 三套文档库与属性表中英文为各自独立数据，直接按目标语言库导出，不做合并；
 * - Markdown 版：FastAPI / Spring 渲染完整正文，OHOS 文档为元数据 + API 索引摘要；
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
  private static readonly OHOS_SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS ohos_docs (\n' +
    '  id TEXT PRIMARY KEY,\n' +
    '  kit TEXT NOT NULL,\n' +
    '  kit_name TEXT NOT NULL DEFAULT \'\',\n' +
    '  kit_display TEXT NOT NULL DEFAULT \'\',\n' +
    '  subsystem TEXT NOT NULL DEFAULT \'\',\n' +
    '  title TEXT NOT NULL,\n' +
    '  category TEXT NOT NULL DEFAULT \'\',\n' +
    '  file_type TEXT NOT NULL DEFAULT \'\',\n' +
    '  file_prefix TEXT NOT NULL DEFAULT \'\',\n' +
    '  is_system_api INTEGER NOT NULL DEFAULT 0,\n' +
    '  is_deprecated INTEGER NOT NULL DEFAULT 0,\n' +
    '  description TEXT NOT NULL DEFAULT \'\',\n' +
    '  import_stmt TEXT NOT NULL DEFAULT \'\',\n' +
    '  api_count INTEGER NOT NULL DEFAULT 0,\n' +
    '  error_code_count INTEGER NOT NULL DEFAULT 0,\n' +
    '  section_count INTEGER NOT NULL DEFAULT 0\n' +
    ');\n' +
    'CREATE TABLE IF NOT EXISTS ohos_doc_body (\n' +
    '  doc_id TEXT PRIMARY KEY,\n' +
    '  body TEXT NOT NULL\n' +
    ');';
  private static readonly FASTAPI_SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS fastapi_pages (\n' +
    '  id TEXT PRIMARY KEY,\n' +
    '  section TEXT NOT NULL,\n' +
    '  title TEXT NOT NULL,\n' +
    '  url TEXT NOT NULL DEFAULT \'\',\n' +
    '  path_json TEXT NOT NULL DEFAULT \'[]\',\n' +
    '  description TEXT NOT NULL DEFAULT \'\',\n' +
    '  depth INTEGER NOT NULL DEFAULT 0,\n' +
    '  sort_order INTEGER NOT NULL DEFAULT 0,\n' +
    '  block_count INTEGER NOT NULL DEFAULT 0\n' +
    ');\n' +
    'CREATE TABLE IF NOT EXISTS fastapi_page_body (\n' +
    '  page_id TEXT PRIMARY KEY,\n' +
    '  body TEXT NOT NULL\n' +
    ');';
  private static readonly SPRING_SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS spring_pages (\n' +
    '  id TEXT PRIMARY KEY,\n' +
    '  section TEXT NOT NULL,\n' +
    '  section_key TEXT NOT NULL DEFAULT \'\',\n' +
    '  title TEXT NOT NULL,\n' +
    '  url TEXT NOT NULL DEFAULT \'\',\n' +
    '  path_json TEXT NOT NULL DEFAULT \'[]\',\n' +
    '  description TEXT NOT NULL DEFAULT \'\',\n' +
    '  depth INTEGER NOT NULL DEFAULT 0,\n' +
    '  sort_order INTEGER NOT NULL DEFAULT 0,\n' +
    '  block_count INTEGER NOT NULL DEFAULT 0,\n' +
    '  has_error INTEGER NOT NULL DEFAULT 0\n' +
    ');\n' +
    'CREATE TABLE IF NOT EXISTS spring_page_body (\n' +
    '  page_id TEXT PRIMARY KEY,\n' +
    '  body TEXT NOT NULL\n' +
    ');';
  private static readonly PROPS_SQL_SCHEMA: string =
    'CREATE TABLE IF NOT EXISTS spring_property (\n' +
    '  name TEXT PRIMARY KEY,\n' +
    '  description TEXT NOT NULL DEFAULT \'\',\n' +
    '  default_value TEXT NOT NULL DEFAULT \'\',\n' +
    '  category TEXT NOT NULL DEFAULT \'\',\n' +
    '  sort_order INTEGER NOT NULL DEFAULT 0\n' +
    ');';
  private static readonly FASTAPI_SPEC: DocLibSpec = new DocLibSpec(
    'fastapi_pages', 'fastapi_page_body', 'page_id', false, 'fastapi',
    '令典 Termpedia FastAPI 文档库', 'Termpedia FastAPI Docs',
    DbExporter.FASTAPI_SQL_SCHEMA);
  private static readonly SPRING_SPEC: DocLibSpec = new DocLibSpec(
    'spring_pages', 'spring_page_body', 'page_id', true, 'spring',
    '令典 Termpedia Spring Boot 文档库', 'Termpedia Spring Boot Docs',
    DbExporter.SPRING_SQL_SCHEMA);

  // 各库导出文件名前缀（预览与实际写盘共用，保证一致）
  static fileBase(db: ExportDb): string {
    if (db === ExportDb.COMMANDS) {
      return 'termpedia-commands';
    }
    if (db === ExportDb.PLDB) {
      return 'termpedia-pldb';
    }
    if (db === ExportDb.OHOS) {
      return 'termpedia-ohosdocs';
    }
    if (db === ExportDb.FASTAPI) {
      return 'termpedia-fastapi';
    }
    if (db === ExportDb.SPRING) {
      return 'termpedia-spring';
    }
    return 'termpedia-springprops';
  }

  static async exportDatabases(
    context: common.Context,
    selected: ExportDb[],
    exportLang: ExportLang,
    format: ExportFormat
  ): Promise<ExportResult[] | null> {
    const dbList: ExportDb[] = [];
    const all: ExportDb[] = [ExportDb.COMMANDS, ExportDb.PLDB, ExportDb.OHOS,
      ExportDb.FASTAPI, ExportDb.SPRING, ExportDb.SPRING_PROPS];
    for (const db of all) {
      if (selected.includes(db)) {
        dbList.push(db);
      }
    }
    if (dbList.length === 0) {
      return null;
    }
    const langTargets: Lang[] = exportLang === ExportLang.ZH ? [Lang.ZH]
      : (exportLang === ExportLang.EN ? [Lang.EN] : [Lang.EN, Lang.ZH]);
    const ext: string = format === ExportFormat.JSON ? 'json'
      : (format === ExportFormat.MD ? 'md' : 'sql');

    // 文件顺序：按库顺序 × 语言顺序，与保存选择器一一对应
    const fileNames: string[] = [];
    for (const db of dbList) {
      for (const l of langTargets) {
        fileNames.push(DbExporter.fileBase(db) + '-' + (l === Lang.ZH ? 'zh' : 'en') + '.' + ext);
      }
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
    for (const db of dbList) {
      for (const target of langTargets) {
        let result: ExportResult;
        if (db === ExportDb.COMMANDS) {
          result = await DbExporter.exportCommandsFile(uris[index], target, format);
        } else if (db === ExportDb.PLDB) {
          result = await DbExporter.exportPldbFile(uris[index], target, format);
        } else if (db === ExportDb.OHOS) {
          result = await DbExporter.exportOhosFile(uris[index], target, format);
        } else if (db === ExportDb.FASTAPI) {
          result = await DbExporter.exportDocPagesFile(uris[index], target, format, DbExporter.FASTAPI_SPEC);
        } else if (db === ExportDb.SPRING) {
          result = await DbExporter.exportDocPagesFile(uris[index], target, format, DbExporter.SPRING_SPEC);
        } else {
          result = await DbExporter.exportPropsFile(uris[index], target, format);
        }
        results.push(result);
        index++;
      }
    }
    return results;
  }

  private static async exportCommandsFile(
    uri: string,
    target: Lang,
    format: ExportFormat
  ): Promise<ExportResult> {
    const db = DbHelper.instance;
    const enStore = await db.store(Lang.EN);
    const zhStore = target === Lang.ZH ? await db.store(Lang.ZH) : null;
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
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: 'commands' };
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

  // ===== FastAPI / Spring 文档库导出 =====

  // 两库表结构同构：一次 JOIN 流式取页元信息 + 正文，直接按目标语言库导出
  private static async exportDocPagesFile(
    uri: string,
    target: Lang,
    format: ExportFormat,
    spec: DocLibSpec
  ): Promise<ExportResult> {
    const db = DbHelper.instance;
    const store = await db.store(target);
    const total: number = await DbExporter.countRows(store, spec.pagesTable);
    const sql: string = 'SELECT p.id, p.section' +
      (spec.hasSectionKey ? ', p.section_key' : '') +
      ', p.title, p.url, p.path_json, p.description, p.depth, p.sort_order, p.block_count' +
      (spec.hasSectionKey ? ', p.has_error' : '') +
      ', b.body FROM ' + spec.pagesTable + ' p LEFT JOIN ' + spec.bodyTable +
      ' b ON b.' + spec.bodyIdCol + ' = p.id ORDER BY p.sort_order';
    const rs: relationalStore.ResultSet = await store.querySql(sql);
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const writer = new ChunkFileWriter(file);
    let count = 0;
    try {
      writer.write(DbExporter.docHeader(target, format, total, spec));
      let first = true;
      while (rs.goToNextRow()) {
        const row: DocPageRow = DbExporter.readDocPageRow(rs, spec.hasSectionKey);
        if (format === ExportFormat.JSON) {
          if (!first) {
            writer.write(',\n');
          }
          writer.write(DbExporter.docPageJsonRow(row, spec.hasSectionKey));
        } else if (format === ExportFormat.MD) {
          if (!first) {
            writer.write('\n---\n\n');
          }
          writer.write(DbExporter.docPageMdRow(row));
        } else {
          writer.write(DbExporter.docPageSqlRow(row, spec));
        }
        first = false;
        count++;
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
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: spec.dbName };
    return result;
  }

  private static readDocPageRow(rs: relationalStore.ResultSet, hasSectionKey: boolean): DocPageRow {
    const r: DocPageRow = new DocPageRow();
    r.id = DbExporter.text(rs, rs.getColumnIndex('id'));
    r.section = DbExporter.text(rs, rs.getColumnIndex('section'));
    if (hasSectionKey) {
      r.sectionKey = DbExporter.text(rs, rs.getColumnIndex('section_key'));
      r.hasError = rs.getLong(rs.getColumnIndex('has_error'));
    }
    r.title = DbExporter.text(rs, rs.getColumnIndex('title'));
    r.url = DbExporter.text(rs, rs.getColumnIndex('url'));
    r.pathJson = DbExporter.text(rs, rs.getColumnIndex('path_json'));
    r.description = DbExporter.text(rs, rs.getColumnIndex('description'));
    r.depth = rs.getLong(rs.getColumnIndex('depth'));
    r.sortOrder = rs.getLong(rs.getColumnIndex('sort_order'));
    r.blockCount = rs.getLong(rs.getColumnIndex('block_count'));
    r.body = DbExporter.text(rs, rs.getColumnIndex('body'));
    return r;
  }

  private static docHeader(lang: Lang, format: ExportFormat, count: number, spec: DocLibSpec): string {
    const zh: boolean = lang === Lang.ZH;
    const title: string = zh ? spec.zhTitle : spec.enTitle;
    const langNote: string = zh ? '语言：zh' : 'Language: en';
    const unit: string = zh ? `共 ${count} 页` : `${count} pages`;
    if (format === ExportFormat.JSON) {
      return '[\n';
    }
    if (format === ExportFormat.MD) {
      return '# ' + title + '\n\n> ' + langNote + ' · ' + unit + '\n\n';
    }
    return '-- ' + title + '\n-- ' + langNote + ' · ' + unit +
      '\n\nBEGIN TRANSACTION;\n' + spec.pagesSqlSchema + '\n';
  }

  private static docPageJsonRow(r: DocPageRow, hasSectionKey: boolean): string {
    let out: string = '{"id":' + JSON.stringify(r.id) +
      ',"section":' + JSON.stringify(r.section);
    if (hasSectionKey) {
      out += ',"sectionKey":' + JSON.stringify(r.sectionKey);
    }
    out += ',"title":' + JSON.stringify(r.title) +
      ',"url":' + JSON.stringify(r.url) +
      ',"path":' + DbExporter.rawJsonArray(r.pathJson) +
      ',"description":' + JSON.stringify(r.description) +
      ',"depth":' + `${r.depth}` +
      ',"sortOrder":' + `${r.sortOrder}` +
      ',"blockCount":' + `${r.blockCount}`;
    if (hasSectionKey) {
      out += ',"hasError":' + (r.hasError !== 0 ? 'true' : 'false');
    }
    out += ',"body":' + DbExporter.rawJsonObject(r.body) + '}';
    return out;
  }

  private static docPageSqlRow(r: DocPageRow, spec: DocLibSpec): string {
    let cols: string = 'id,section';
    let vals: string = DbExporter.sqlStr(r.id) + ',' + DbExporter.sqlStr(r.section);
    if (spec.hasSectionKey) {
      cols += ',section_key';
      vals += ',' + DbExporter.sqlStr(r.sectionKey);
    }
    cols += ',title,url,path_json,description,depth,sort_order,block_count';
    vals += ',' + DbExporter.sqlStr(r.title) + ',' + DbExporter.sqlStr(r.url) + ',' +
      DbExporter.sqlStr(DbExporter.rawJsonArray(r.pathJson)) + ',' +
      DbExporter.sqlStr(r.description) + ',' +
      `${r.depth}` + ',' + `${r.sortOrder}` + ',' + `${r.blockCount}`;
    if (spec.hasSectionKey) {
      cols += ',has_error';
      vals += ',' + `${r.hasError}`;
    }
    let out: string = 'INSERT INTO ' + spec.pagesTable + ' (' + cols + ') VALUES (' + vals + ');\n';
    if (r.body.trim() !== '') {
      out += 'INSERT INTO ' + spec.bodyTable + ' (' + spec.bodyIdCol + ',body) VALUES (' +
        DbExporter.sqlStr(r.id) + ',' + DbExporter.sqlStr(r.body) + ');\n';
    }
    return out;
  }

  private static docPageMdRow(r: DocPageRow): string {
    const parts: string[] = [];
    parts.push('## ' + r.title + '\n\n');
    const crumbs: string[] = DbExporter.parseJsonStringArray(r.pathJson);
    const metaParts: string[] = [];
    if (r.section !== '') {
      metaParts.push(r.section);
    }
    if (crumbs.length > 0) {
      metaParts.push(crumbs.join(' › '));
    }
    if (metaParts.length > 0) {
      parts.push('> ' + metaParts.join(' · ') + '\n\n');
    }
    if (r.description !== '') {
      parts.push(r.description + '\n\n');
    }
    if (r.url !== '') {
      parts.push('[' + r.url + '](' + r.url + ')\n\n');
    }
    if (r.body.trim() !== '') {
      const doc: FastapiBody = parseDocBody(r.body);
      parts.push(DbExporter.docBlocksMd(doc.blocks));
    }
    return parts.join('');
  }

  // FastAPI / Spring 共享正文块 → Markdown（与 parseDocBody 的规整结构一一对应）
  private static docBlocksMd(blocks: FastapiBlock[]): string {
    let out = '';
    for (let i = 0; i < blocks.length; i++) {
      out += DbExporter.docBlockMd(blocks[i]);
    }
    return out;
  }

  private static docBlockMd(b: FastapiBlock): string {
    if (b.t === 'h') {
      const level: number = Math.max(2, Math.min(b.level + 1, 6));
      let hashes = '';
      for (let i = 0; i < level; i++) {
        hashes += '#';
      }
      return hashes + ' ' + b.text + '\n\n';
    }
    if (b.t === 'p') {
      const s: string = DbExporter.docSegsMd(b.segs);
      return s === '' ? '' : s + '\n\n';
    }
    if (b.t === 'code') {
      return '```' + b.lang + '\n' + b.text + '\n```\n\n';
    }
    if (b.t === 'q') {
      const s: string = DbExporter.docSegsMd(b.segs);
      return s === '' ? '' : DbExporter.quoteLines(s) + '\n\n';
    }
    if (b.t === 'hr') {
      return '---\n\n';
    }
    if (b.t === 'list') {
      let out = '';
      for (let i = 0; i < b.items.length; i++) {
        out += (b.ordered ? `${i + 1}. ` : '- ') + DbExporter.docSegsMd(b.items[i]) + '\n';
      }
      return out + '\n';
    }
    if (b.t === 'table') {
      if (b.headers.length === 0) {
        return '';
      }
      let out: string = '| ' + DbExporter.joinCells(b.headers) + ' |\n';
      let sep = '|';
      for (let i = 0; i < b.headers.length; i++) {
        sep += ' --- |';
      }
      out += sep + '\n';
      for (let i = 0; i < b.rows.length; i++) {
        out += '| ' + DbExporter.joinCells(b.rows[i]) + ' |\n';
      }
      return out + '\n';
    }
    if (b.t === 'note') {
      const title: string = b.title !== '' ? b.title : b.kind;
      const inner: string = DbExporter.docBlocksMd(b.blocks);
      if (inner === '') {
        return title !== '' ? '> **' + title + '**\n\n' : '';
      }
      const head: string = title !== '' ? '> **' + title + '**\n' : '';
      return head + DbExporter.quoteLines(inner).replace(/\n+$/, '') + '\n\n';
    }
    if (b.t === 'det') {
      if (b.summary === '') {
        return DbExporter.docBlocksMd(b.blocks);
      }
      return '<details>\n<summary>' + DbExporter.mdCell(b.summary) + '</summary>\n\n' +
        DbExporter.docBlocksMd(b.blocks) + '</details>\n\n';
    }
    return '';
  }

  private static joinCells(cells: string[]): string {
    const out: string[] = [];
    for (let i = 0; i < cells.length; i++) {
      out.push(DbExporter.mdCell(cells[i]));
    }
    return out.join(' | ');
  }

  // 行内 segment：t 文本 / c 行内代码 / b 粗体 / e 强调 / a 链接 → Markdown 行内语法
  private static docSegsMd(segs: FastapiSeg[]): string {
    const parts: string[] = [];
    for (let i = 0; i < segs.length; i++) {
      const k: string = segs[i].k;
      if (k === 'c') {
        parts.push('`' + segs[i].v + '`');
      } else if (k === 'b') {
        parts.push('**' + segs[i].v + '**');
      } else if (k === 'e') {
        parts.push('*' + segs[i].v + '*');
      } else if (k === 'a') {
        parts.push(segs[i].href !== '' ? '[' + segs[i].v + '](' + segs[i].href + ')' : segs[i].v);
      } else {
        parts.push(segs[i].v);
      }
    }
    return parts.join('');
  }

  // 逐行加 > 引用前缀（空行转为 >，保持引用块连续）
  private static quoteLines(s: string): string {
    const lines: string[] = s.split('\n');
    const out: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const ln: string = lines[i];
      out.push(ln.trim() === '' ? '>' : '> ' + ln);
    }
    return out.join('\n');
  }

  private static parseJsonStringArray(raw: string): string[] {
    const out: string[] = [];
    if (raw.trim() === '') {
      return out;
    }
    try {
      const parsed = JSON.parse(raw) as string[];
      if (Array.isArray(parsed)) {
        for (const item of parsed) {
          if (typeof item === 'string') {
            out.push(item);
          }
        }
      }
    } catch (err) {
      // 损坏按空处理
    }
    return out;
  }

  // ===== OpenHarmony 文档库导出 =====

  // Markdown 版为元数据 + API 索引 + 错误码摘要；完整正文见 JSON / SQL
  private static async exportOhosFile(
    uri: string,
    target: Lang,
    format: ExportFormat
  ): Promise<ExportResult> {
    const db = DbHelper.instance;
    const store = await db.store(target);
    const total: number = await DbExporter.countRows(store, 'ohos_docs');
    const sql: string =
      'SELECT d.id, d.kit, d.kit_name, d.kit_display, d.subsystem, d.title, d.category, ' +
      'd.file_type, d.file_prefix, d.is_system_api, d.is_deprecated, d.description, ' +
      'd.import_stmt, d.api_count, d.error_code_count, d.section_count, b.body ' +
      'FROM ohos_docs d LEFT JOIN ohos_doc_body b ON b.doc_id = d.id ' +
      'ORDER BY d.kit, d.title';
    const rs: relationalStore.ResultSet = await store.querySql(sql);
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const writer = new ChunkFileWriter(file);
    let count = 0;
    try {
      writer.write(DbExporter.ohosHeader(target, format, total));
      let first = true;
      while (rs.goToNextRow()) {
        const row: OhosRow = DbExporter.readOhosRow(rs);
        if (format === ExportFormat.JSON) {
          if (!first) {
            writer.write(',\n');
          }
          writer.write(DbExporter.ohosJsonRow(row));
        } else if (format === ExportFormat.MD) {
          if (!first) {
            writer.write('\n---\n\n');
          }
          writer.write(DbExporter.ohosMdRow(row, target));
        } else {
          writer.write(DbExporter.ohosSqlRow(row));
        }
        first = false;
        count++;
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
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: 'ohos' };
    return result;
  }

  private static readOhosRow(rs: relationalStore.ResultSet): OhosRow {
    const r: OhosRow = new OhosRow();
    r.id = DbExporter.text(rs, rs.getColumnIndex('id'));
    r.kit = DbExporter.text(rs, rs.getColumnIndex('kit'));
    r.kitName = DbExporter.text(rs, rs.getColumnIndex('kit_name'));
    r.kitDisplay = DbExporter.text(rs, rs.getColumnIndex('kit_display'));
    r.subsystem = DbExporter.text(rs, rs.getColumnIndex('subsystem'));
    r.title = DbExporter.text(rs, rs.getColumnIndex('title'));
    r.category = DbExporter.text(rs, rs.getColumnIndex('category'));
    r.fileType = DbExporter.text(rs, rs.getColumnIndex('file_type'));
    r.filePrefix = DbExporter.text(rs, rs.getColumnIndex('file_prefix'));
    r.isSystemApi = rs.getLong(rs.getColumnIndex('is_system_api'));
    r.isDeprecated = rs.getLong(rs.getColumnIndex('is_deprecated'));
    r.description = DbExporter.text(rs, rs.getColumnIndex('description'));
    r.importStmt = DbExporter.text(rs, rs.getColumnIndex('import_stmt'));
    r.apiCount = rs.getLong(rs.getColumnIndex('api_count'));
    r.errorCodeCount = rs.getLong(rs.getColumnIndex('error_code_count'));
    r.sectionCount = rs.getLong(rs.getColumnIndex('section_count'));
    r.body = DbExporter.text(rs, rs.getColumnIndex('body'));
    return r;
  }

  private static ohosHeader(lang: Lang, format: ExportFormat, count: number): string {
    const zh: boolean = lang === Lang.ZH;
    const title: string = zh ? '令典 Termpedia OpenHarmony 文档库' : 'Termpedia OpenHarmony Docs';
    const langNote: string = zh ? '语言：zh' : 'Language: en';
    const unit: string = zh ? `共 ${count} 篇` : `${count} docs`;
    if (format === ExportFormat.JSON) {
      return '[\n';
    }
    if (format === ExportFormat.MD) {
      const mdNote: string = zh
        ? '本 Markdown 版为元数据与 API 索引摘要，完整章节正文请导出 JSON / SQL'
        : 'This Markdown edition is a metadata & API index digest; export JSON / SQL for full bodies';
      return '# ' + title + '\n\n> ' + langNote + ' · ' + unit + '\n> ' + mdNote + '\n\n';
    }
    return '-- ' + title + '\n-- ' + langNote + ' · ' + unit +
      '\n\nBEGIN TRANSACTION;\n' + DbExporter.OHOS_SQL_SCHEMA + '\n';
  }

  private static ohosJsonRow(r: OhosRow): string {
    return '{"id":' + JSON.stringify(r.id) +
      ',"kit":' + JSON.stringify(r.kit) +
      ',"kitName":' + JSON.stringify(r.kitName) +
      ',"kitDisplay":' + JSON.stringify(r.kitDisplay) +
      ',"subsystem":' + JSON.stringify(r.subsystem) +
      ',"title":' + JSON.stringify(r.title) +
      ',"category":' + JSON.stringify(r.category) +
      ',"fileType":' + JSON.stringify(r.fileType) +
      ',"filePrefix":' + JSON.stringify(r.filePrefix) +
      ',"isSystemApi":' + (r.isSystemApi !== 0 ? 'true' : 'false') +
      ',"isDeprecated":' + (r.isDeprecated !== 0 ? 'true' : 'false') +
      ',"description":' + JSON.stringify(r.description) +
      ',"importStmt":' + JSON.stringify(r.importStmt) +
      ',"apiCount":' + `${r.apiCount}` +
      ',"errorCodeCount":' + `${r.errorCodeCount}` +
      ',"sectionCount":' + `${r.sectionCount}` +
      ',"body":' + DbExporter.rawJsonObject(r.body) + '}';
  }

  private static ohosSqlRow(r: OhosRow): string {
    let out: string = 'INSERT INTO ohos_docs (id,kit,kit_name,kit_display,subsystem,title,category,' +
      'file_type,file_prefix,is_system_api,is_deprecated,description,import_stmt,' +
      'api_count,error_code_count,section_count) VALUES (' +
      DbExporter.sqlStr(r.id) + ',' +
      DbExporter.sqlStr(r.kit) + ',' +
      DbExporter.sqlStr(r.kitName) + ',' +
      DbExporter.sqlStr(r.kitDisplay) + ',' +
      DbExporter.sqlStr(r.subsystem) + ',' +
      DbExporter.sqlStr(r.title) + ',' +
      DbExporter.sqlStr(r.category) + ',' +
      DbExporter.sqlStr(r.fileType) + ',' +
      DbExporter.sqlStr(r.filePrefix) + ',' +
      `${r.isSystemApi}` + ',' +
      `${r.isDeprecated}` + ',' +
      DbExporter.sqlStr(r.description) + ',' +
      DbExporter.sqlStr(r.importStmt) + ',' +
      `${r.apiCount}` + ',' +
      `${r.errorCodeCount}` + ',' +
      `${r.sectionCount}` + ');\n';
    if (r.body.trim() !== '') {
      out += 'INSERT INTO ohos_doc_body (doc_id,body) VALUES (' +
        DbExporter.sqlStr(r.id) + ',' + DbExporter.sqlStr(r.body) + ');\n';
    }
    return out;
  }

  private static ohosMdRow(r: OhosRow, lang: Lang): string {
    const zh: boolean = lang === Lang.ZH;
    const parts: string[] = [];
    parts.push('## ' + r.title + '\n\n');
    const metaParts: string[] = [];
    if (r.kitDisplay !== '') {
      metaParts.push(r.kitDisplay);
    } else if (r.kit !== '') {
      metaParts.push(r.kit);
    }
    if (r.subsystem !== '') {
      metaParts.push(r.subsystem);
    }
    if (r.category !== '') {
      metaParts.push(r.category);
    }
    if (r.isSystemApi !== 0) {
      metaParts.push(zh ? '系统 API' : 'system API');
    }
    if (r.isDeprecated !== 0) {
      metaParts.push(zh ? '已废弃' : 'deprecated');
    }
    if (metaParts.length > 0) {
      parts.push('> ' + metaParts.join(' · ') + '\n\n');
    }
    if (r.importStmt !== '') {
      parts.push('```ts\n' + r.importStmt + '\n```\n\n');
    }
    if (r.description !== '') {
      parts.push(r.description + '\n\n');
    }
    if (r.body.trim() !== '') {
      let body: OhosDocBody | null = null;
      try {
        body = JSON.parse(r.body) as OhosDocBody;
      } catch (err) {
        body = null;
      }
      if (body !== null && Array.isArray(body.apis) && body.apis.length > 0) {
        parts.push('**' + (zh ? `API（${body.apis.length}）` : `APIs (${body.apis.length})`) + '**\n\n');
        for (let i = 0; i < body.apis.length; i++) {
          parts.push(DbExporter.ohosApiLine(body.apis[i], zh));
        }
        parts.push('\n');
      }
      if (body !== null && Array.isArray(body.errorCodes) && body.errorCodes.length > 0) {
        parts.push('**' + (zh ? '错误码' : 'Error codes') + '**\n\n');
        parts.push('| ' + (zh ? '代码 | 名称 | 说明' : 'Code | Name | Description') + ' |\n');
        parts.push('| --- | --- | --- |\n');
        for (let i = 0; i < body.errorCodes.length; i++) {
          const ec = body.errorCodes[i];
          parts.push('| ' + DbExporter.mdCell(ec.code) + ' | ' + DbExporter.mdCell(ec.name) +
            ' | ' + DbExporter.mdCell(ec.description) + ' |\n');
        }
        parts.push('\n');
      }
    }
    return parts.join('');
  }

  private static ohosApiLine(api: OhosApi, zh: boolean): string {
    const bits: string[] = [];
    if (api.since !== '') {
      bits.push('since ' + api.since);
    }
    if (api.syscap !== '') {
      bits.push(api.syscap);
    }
    if (api.deprecated !== 0) {
      bits.push(zh ? '已废弃' : 'deprecated');
    }
    let line: string = '- `' + api.name + '`';
    if (bits.length > 0) {
      line += '（' + bits.join(' · ') + '）';
    }
    const desc: string = DbExporter.firstLine(api.description);
    if (desc !== '') {
      line += ' — ' + DbExporter.mdCell(desc);
    }
    return line + '\n';
  }

  // ===== Spring Boot 属性表导出 =====

  private static async exportPropsFile(
    uri: string,
    target: Lang,
    format: ExportFormat
  ): Promise<ExportResult> {
    const db = DbHelper.instance;
    const store = await db.store(target);
    const total: number = await DbExporter.countRows(store, 'spring_property');
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT name, description, default_value, category, sort_order ' +
      'FROM spring_property ORDER BY sort_order');
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const writer = new ChunkFileWriter(file);
    let count = 0;
    try {
      writer.write(DbExporter.propsHeader(target, format, total));
      let first = true;
      let lastCategory = '';
      while (rs.goToNextRow()) {
        const row: PropRow = new PropRow();
        row.name = DbExporter.text(rs, rs.getColumnIndex('name'));
        row.description = DbExporter.text(rs, rs.getColumnIndex('description'));
        row.defaultValue = DbExporter.text(rs, rs.getColumnIndex('default_value'));
        row.category = DbExporter.text(rs, rs.getColumnIndex('category'));
        row.sortOrder = rs.getLong(rs.getColumnIndex('sort_order'));
        if (format === ExportFormat.JSON) {
          if (!first) {
            writer.write(',\n');
          }
          writer.write(DbExporter.propsJsonRow(row));
        } else if (format === ExportFormat.MD) {
          // sort_order 天然按分类连续：分类变化时输出分类标题与表头
          if (row.category !== lastCategory) {
            if (!first) {
              writer.write('\n');
            }
            writer.write(DbExporter.propsMdCategory(row.category, target));
            lastCategory = row.category;
          }
          writer.write(DbExporter.propsMdRow(row));
        } else {
          writer.write(DbExporter.propsSqlRow(row));
        }
        first = false;
        count++;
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
    const result: ExportResult = { uri: uri, bytes: writer.bytes, count: count, database: 'springProps' };
    return result;
  }

  private static propsHeader(lang: Lang, format: ExportFormat, count: number): string {
    const zh: boolean = lang === Lang.ZH;
    const title: string = zh ? '令典 Termpedia Spring Boot 属性表' : 'Termpedia Spring Boot Properties';
    const langNote: string = zh ? '语言：zh' : 'Language: en';
    const unit: string = zh ? `共 ${count} 项` : `${count} properties`;
    if (format === ExportFormat.JSON) {
      return '[\n';
    }
    if (format === ExportFormat.MD) {
      return '# ' + title + '\n\n> ' + langNote + ' · ' + unit + '\n\n';
    }
    return '-- ' + title + '\n-- ' + langNote + ' · ' + unit +
      '\n\nBEGIN TRANSACTION;\n' + DbExporter.PROPS_SQL_SCHEMA + '\n';
  }

  private static propsJsonRow(r: PropRow): string {
    return '{"name":' + JSON.stringify(r.name) +
      ',"description":' + JSON.stringify(r.description) +
      ',"defaultValue":' + JSON.stringify(r.defaultValue) +
      ',"category":' + JSON.stringify(r.category) +
      ',"sortOrder":' + `${r.sortOrder}` + '}';
  }

  private static propsSqlRow(r: PropRow): string {
    return 'INSERT INTO spring_property (name,description,default_value,category,sort_order) VALUES (' +
      DbExporter.sqlStr(r.name) + ',' +
      DbExporter.sqlStr(r.description) + ',' +
      DbExporter.sqlStr(r.defaultValue) + ',' +
      DbExporter.sqlStr(r.category) + ',' +
      `${r.sortOrder}` + ');\n';
  }

  private static propsMdCategory(category: string, lang: Lang): string {
    const zh: boolean = lang === Lang.ZH;
    const label: string = category !== '' ? category : (zh ? '未分类' : 'Uncategorized');
    return '## ' + label + '\n\n| ' +
      (zh ? '属性 | 默认值 | 说明' : 'Property | Default | Description') +
      ' |\n| --- | --- | --- |\n';
  }

  private static propsMdRow(r: PropRow): string {
    return '| `' + DbExporter.mdCell(r.name) + '` | ' + DbExporter.mdCell(r.defaultValue) +
      ' | ' + DbExporter.mdCell(r.description) + ' |\n';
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

  // 正文 JSON 对象透传（损坏时输出 null，保证整体 JSON 合法）
  private static rawJsonObject(s: string): string {
    const v = s.trim();
    return v.startsWith('{') ? v : 'null';
  }

  // 取首行（API 一行摘要用，避免多行描述撑爆列表）
  private static firstLine(s: string): string {
    const idx: number = s.indexOf('\n');
    return idx >= 0 ? s.substring(0, idx) : s;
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
