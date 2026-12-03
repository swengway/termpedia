import { Lang } from '../common/Theme';

// ===== 列表轻量模型（对应 languages 表的展示列） =====
export interface PldbSummary {
  id: string;
  name: string;
  appeared: number;      // 0 = 未知
  creators: string;
  country: string;
  rank: number;          // PLDB 排名，1 为最热
  score: number;         // pldbScore
  primaryTag: string;
  isLanguage: boolean;
  aka: string;
  summary: string;       // githubRepo_description ∥ wikipedia_summary
  stars: number;         // githubRepo_stars
  usersEstimate: number;
  jobsEstimate: number;
  bookCount: number;
}

export function emptyPldbSummary(): PldbSummary {
  return {
    id: '', name: '', appeared: 0, creators: '', country: '',
    rank: 0, score: 0, primaryTag: '', isLanguage: true,
    aka: '', summary: '', stars: 0, usersEstimate: 0,
    jobsEstimate: 0, bookCount: 0
  };
}

// ===== primaryTag 元数据（已知 12 类，未知的归入"其他"） =====
export interface PldbTagMeta {
  key: string;
  zh: string;
  en: string;
}

export const PLDB_OTHER_TAG: string = '__other__';

export const PLDB_TAG_META: PldbTagMeta[] = [
  { key: 'pl', zh: '编程语言', en: 'Language' },
  { key: 'application', zh: '应用程序', en: 'Application' },
  { key: 'queryLanguage', zh: '查询语言', en: 'Query Language' },
  { key: 'textMarkup', zh: '文本标记', en: 'Text Markup' },
  { key: 'dataNotation', zh: '数据表示', en: 'Data Notation' },
  { key: 'grammarLanguage', zh: '文法语言', en: 'Grammar Language' },
  { key: 'protocol', zh: '协议', en: 'Protocol' },
  { key: 'xmlFormat', zh: 'XML 格式', en: 'XML Format' },
  { key: 'esolang', zh: '趣致语言', en: 'Esolang' },
  { key: 'editor', zh: '编辑器', en: 'Editor' },
  { key: 'template', zh: '模板语言', en: 'Template' },
  { key: 'binaryDataFormat', zh: '二进制格式', en: 'Binary Format' }
];

export function pldbTagLabel(key: string, lang: Lang): string {
  for (const meta of PLDB_TAG_META) {
    if (meta.key === key) {
      return lang === Lang.ZH ? meta.zh : meta.en;
    }
  }
  return key;
}

export function pldbIsKnownTag(key: string): boolean {
  for (const meta of PLDB_TAG_META) {
    if (meta.key === key) {
      return true;
    }
  }
  return false;
}

// ===== raw 记录取值辅助 =====
// PLDB 每条记录是约 396 个字段的扁平对象，且上游会持续新增字段，
// 逐字段声明不现实：统一用 Record<string, Object> 承载，取值时按 typeof 归一化。
export type PldbRawRecord = Record<string, Object>;

export function pldbRawParse(raw: string): PldbRawRecord | null {
  try {
    return JSON.parse(raw) as PldbRawRecord;
  } catch (err) {
    return null;
  }
}

export function pldbStr(rec: PldbRawRecord, key: string): string {
  const v: Object | undefined = rec[key];
  return typeof v === 'string' ? v : '';
}

export function pldbNum(rec: PldbRawRecord, key: string): number {
  const v: Object | undefined = rec[key];
  if (typeof v === 'number') {
    return v;
  }
  if (typeof v === 'string') {
    const n: number = Number(v);
    return Number.isNaN(n) ? 0 : n;
  }
  return 0;
}

// 混合类型归一化：isFinished / isOpenSource 同时存在 boolean 与 "true"/"false" 字符串两种形态
export function pldbBool(rec: PldbRawRecord, key: string): boolean {
  const v: Object | undefined = rec[key];
  if (typeof v === 'boolean') {
    return v;
  }
  if (typeof v === 'string') {
    return v.toLowerCase() === 'true';
  }
  return false;
}

export function pldbHas(rec: PldbRawRecord, key: string): boolean {
  return rec[key] !== undefined;
}

// 中文记录的 has* 特性键与语法 token 键已汉化为中文键名，
// 以英文记录为底、中文字段覆盖合并：既保留英文键名供固定字段读取（token 等），
// 又保留中文特性键与译文，保证中文模式下语言特性等字段不丢失
export function mergePldbRaw(zhRaw: string, enRaw: string): string {
  const zhRec: PldbRawRecord | null = pldbRawParse(zhRaw);
  const enRec: PldbRawRecord | null = pldbRawParse(enRaw);
  if (zhRec === null) {
    return enRaw;
  }
  if (enRec === null) {
    return zhRaw;
  }
  const merged: PldbRawRecord = {};
  const enKeys: string[] = Object.keys(enRec);
  for (const k of enKeys) {
    const v: Object | undefined = enRec[k];
    if (v !== undefined) {
      merged[k] = v;
    }
  }
  const zhKeys: string[] = Object.keys(zhRec);
  for (const k of zhKeys) {
    const v: Object | undefined = zhRec[k];
    if (v !== undefined) {
      merged[k] = v;
    }
  }
  return JSON.stringify(merged);
}

// ===== 详情展示模型 =====
export interface PldbStatTile {
  zh: string;
  en: string;
  value: string;
}

export interface PldbLinkItem {
  zh: string;
  en: string;
  url: string;
}

export interface PldbRelationGroup {
  key: string;
  zh: string;
  en: string;
  ids: string[];
}

export interface PldbBookRow {
  title: string;
  meta: string;
}

export interface PldbPaperRow {
  title: string;
  meta: string;
}

export interface PldbNewsRow {
  title: string;
  meta: string;
  url: string;
}

export interface PldbFieldMeta {
  key: string;
  zh: string;
  en: string;
}

// 语言间关系（值均为空格分隔的 id 串，100% 可解析）
export const PLDB_RELATION_FIELDS: PldbFieldMeta[] = [
  { key: 'influencedBy', zh: '受影响于', en: 'Influenced by' },
  { key: 'writtenIn', zh: '实现语言', en: 'Written in' },
  { key: 'compilesTo', zh: '编译目标', en: 'Compiles to' },
  { key: 'supersetOf', zh: '超集', en: 'Superset of' },
  { key: 'subsetOf', zh: '子集', en: 'Subset of' },
  { key: 'dialectOf', zh: '方言', en: 'Dialect of' },
  { key: 'implementationOf', zh: '实现自', en: 'Implementation of' },
  { key: 'extensionOf', zh: '扩展自', en: 'Extension of' },
  { key: 'forkOf', zh: '分支自', en: 'Fork of' },
  { key: 'successorOf', zh: '后继于', en: 'Successor of' },
  { key: 'renamedTo', zh: '更名为', en: 'Renamed to' },
  { key: 'related', zh: '相关', en: 'Related' },
  { key: 'wikipedia_related', zh: '参见（Wikipedia）', en: 'See also (Wikipedia)' }
];

// 相关链接（只收录 http/https 值）
export const PLDB_LINK_FIELDS: PldbFieldMeta[] = [
  { key: 'website', zh: '官网', en: 'Website' },
  { key: 'wikipedia', zh: '维基百科', en: 'Wikipedia' },
  { key: 'docs', zh: '文档', en: 'Docs' },
  { key: 'spec', zh: '规范', en: 'Specification' },
  { key: 'reference', zh: '参考手册', en: 'Reference' },
  { key: 'ebook', zh: '电子书', en: 'E-book' },
  { key: 'githubRepo', zh: 'GitHub 仓库', en: 'GitHub repo' },
  { key: 'mainRepo', zh: '主仓库', en: 'Main repo' },
  { key: 'gitRepo', zh: 'Git 仓库', en: 'Git repo' },
  { key: 'gitlabRepo', zh: 'GitLab 仓库', en: 'GitLab repo' },
  { key: 'sourcehutRepo', zh: 'Sourcehut 仓库', en: 'Sourcehut repo' },
  { key: 'packageRepository', zh: '包仓库', en: 'Package registry' },
  { key: 'webRepl', zh: '在线运行', en: 'Web REPL' },
  { key: 'replit', zh: 'Replit', en: 'Replit' },
  { key: 'rijuRepl', zh: 'Riju REPL', en: 'Riju REPL' },
  { key: 'exercism', zh: 'Exercism 练习', en: 'Exercism' },
  { key: 'rosettaCode', zh: 'Rosetta Code', en: 'Rosetta Code' },
  { key: 'subreddit', zh: 'Reddit 社区', en: 'Subreddit' },
  { key: 'meetup', zh: 'Meetup 社区', en: 'Meetup' },
  { key: 'proposals', zh: '语言提案', en: 'Proposals' },
  { key: 'annualReportsUrl', zh: '年度报告', en: 'Annual report' },
  { key: 'hopl', zh: 'HOPL 历史', en: 'HOPL' },
  { key: 'jupyterKernel', zh: 'Jupyter 内核', en: 'Jupyter kernel' }
];

export function pldbFormatNum(n: number): string {
  const v: number = Math.floor(Math.abs(n));
  let out: string = '';
  let rest: number = v;
  while (rest >= 1000) {
    const tail: number = rest % 1000;
    out = ',' + tail.toString().padStart(3, '0') + out;
    rest = Math.floor(rest / 1000);
  }
  out = rest.toString() + out;
  return n < 0 ? '-' + out : out;
}

// hasFooBar → "Foo Bar"
export function pldbFeatureLabel(key: string): string {
  const raw: string = key.indexOf('has') === 0 ? key.substring(3) : key;
  let out: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: string = raw.charAt(i);
    if (ch >= 'A' && ch <= 'Z' && i > 0) {
      out += ' ';
    }
    out += ch;
  }
  return out;
}

// 键名是否含 CJK 字符（中文记录的 has* 特性键已整体汉化为中文键，值为布尔）
export function pldbHasHan(text: string): boolean {
  for (let i = 0; i < text.length; i++) {
    const c: number = text.charCodeAt(i);
    if (c >= 0x4E00 && c <= 0x9FFF) {
      return true;
    }
  }
  return false;
}

// 特性标签枚举（已排序）：中文记录直接以中文键为标签，英文记录用 has* 键。
// 上游新增字段自动纳入，无需改代码
export function pldbFeatureList(rec: PldbRawRecord): string[] {
  const features: string[] = [];
  const keys: string[] = Object.keys(rec);
  let zhFeature = false;
  for (const k of keys) {
    if (pldbHasHan(k) && pldbBool(rec, k)) {
      zhFeature = true;
      break;
    }
  }
  for (const k of keys) {
    if (zhFeature) {
      if (pldbHasHan(k) && pldbBool(rec, k)) {
        features.push(k);
      }
    } else if (k.indexOf('has') === 0 && pldbBool(rec, k)) {
      features.push(pldbFeatureLabel(k));
    }
  }
  features.sort((a: string, b: string): number => {
    return a < b ? -1 : (a > b ? 1 : 0);
  });
  return features;
}

// 内嵌子表解析：首行是表头，行间 \n 分隔，列间 | 分隔
function parsePipeRows(value: string, cap: number): string[][] {
  const out: string[][] = [];
  if (value === '') {
    return out;
  }
  const lines: string[] = value.split('\n');
  for (let i = 1; i < lines.length; i++) {
    const line: string = lines[i].trim();
    if (line === '') {
      continue;
    }
    out.push(line.split('|'));
    if (out.length >= cap) {
      break;
    }
  }
  return out;
}

function cellAt(cells: string[], index: number): string {
  if (index < cells.length) {
    return cells[index].trim();
  }
  return '';
}

function joinMeta(parts: string[]): string {
  const kept: string[] = [];
  for (const p of parts) {
    if (p !== '') {
      kept.push(p);
    }
  }
  return kept.join(' · ');
}

// ===== 详情视图：从 raw JSON 一次性构建，页面只做渲染 =====
export class PldbDetailData {
  id: string = '';
  name: string = '';
  aka: string = '';
  tag: string = '';
  rank: number = 0;
  score: number = 0;
  appeared: number = 0;
  creators: string = '';
  country: string = '';
  lab: string = '';
  latestVersion: string = '';
  isOpenSource: boolean = false;
  summary: string = '';
  funFact: string = '';
  example: string = '';
  measurements: number = 0;
  stats: PldbStatTile[] = [];
  links: PldbLinkItem[] = [];
  relations: PldbRelationGroup[] = [];
  features: string[] = [];
  tokens: PldbStatTile[] = [];
  goodreads: PldbBookRow[] = [];
  isbndb: PldbBookRow[] = [];
  papers: PldbPaperRow[] = [];
  news: PldbNewsRow[] = [];

  static fromRaw(raw: string): PldbDetailData | null {
    const rec: PldbRawRecord | null = pldbRawParse(raw);
    if (rec === null) {
      return null;
    }
    const d: PldbDetailData = new PldbDetailData();
    d.id = pldbStr(rec, 'id');
    if (d.id === '') {
      return null;
    }
    d.name = pldbStr(rec, 'name');
    if (d.name === '') {
      d.name = d.id;
    }
    d.aka = pldbStr(rec, 'aka');
    d.tag = pldbStr(rec, 'primaryTag');
    d.rank = pldbNum(rec, 'rank');
    d.score = pldbNum(rec, 'pldbScore');
    d.appeared = pldbNum(rec, 'appeared');
    d.creators = pldbStr(rec, 'creators');
    d.country = pldbStr(rec, 'country');
    d.lab = pldbStr(rec, 'lab');
    d.latestVersion = pldbStr(rec, 'latestVersion');
    d.isOpenSource = pldbHas(rec, 'isOpenSource') && pldbBool(rec, 'isOpenSource');
    d.measurements = pldbNum(rec, 'measurements');
    d.funFact = pldbStr(rec, 'funFact');

    d.summary = pldbStr(rec, 'wikipedia_summary');
    if (d.summary === '') {
      d.summary = pldbStr(rec, 'githubRepo_description');
    }

    // 示例代码：优先精简的 Hello World 来源，wikipedia_example 最杂故垫底
    d.example = pldbStr(rec, 'leachim6_example');
    if (d.example === '') {
      d.example = pldbStr(rec, 'helloWorldCollection');
    }
    if (d.example === '') {
      d.example = pldbStr(rec, 'rijuRepl_example');
    }
    if (d.example === '') {
      d.example = pldbStr(rec, 'linguistGrammarRepo_example');
    }
    if (d.example === '') {
      d.example = pldbStr(rec, 'wikipedia_example');
    }

    d.stats = [];
    PldbDetailData.pushStat(d.stats, 'GitHub Stars', 'GitHub Stars',
      pldbNum(rec, 'githubRepo_stars'), '');
    PldbDetailData.pushStat(d.stats, 'Forks', 'Forks',
      pldbNum(rec, 'githubRepo_forks'), '');
    PldbDetailData.pushStat(d.stats, '用户估计', 'User est.',
      pldbNum(rec, 'numberOfUsersEstimate'), '');
    PldbDetailData.pushStat(d.stats, '岗位估计', 'Job est.',
      pldbNum(rec, 'numberOfJobsEstimate'), '');
    PldbDetailData.pushStat(d.stats, '书籍', 'Books',
      pldbNum(rec, 'bookCount'), '');
    PldbDetailData.pushStat(d.stats, '论文', 'Papers',
      pldbNum(rec, 'paperCount'), '');
    PldbDetailData.pushStat(d.stats, 'PLDB 分', 'PLDB score',
      pldbNum(rec, 'pldbScore'), '');
    PldbDetailData.pushStat(d.stats, 'TIOBE 排名', 'TIOBE rank',
      pldbNum(rec, 'tiobe_currentRank'), '#');
    PldbDetailData.pushStat(d.stats, '词频排名', 'Word rank',
      pldbNum(rec, 'wordRank'), '#');
    PldbDetailData.pushStat(d.stats, 'Wiki 日浏览', 'Wiki views/day',
      pldbNum(rec, 'wikipedia_dailyPageViews'), '');
    PldbDetailData.pushStat(d.stats, 'Wiki 反链', 'Wiki backlinks',
      pldbNum(rec, 'wikipedia_backlinksCount'), '');
    PldbDetailData.pushStat(d.stats, 'Meetup 成员', 'Meetup members',
      pldbNum(rec, 'meetup_memberCount'), '');
    PldbDetailData.pushStat(d.stats, 'GitHub 仓库', 'GitHub repos',
      pldbNum(rec, 'githubLanguage_repos'), '');

    d.links = [];
    for (const meta of PLDB_LINK_FIELDS) {
      const url: string = pldbStr(rec, meta.key);
      if (url.indexOf('http') === 0) {
        d.links.push({ zh: meta.zh, en: meta.en, url: url });
      }
    }

    d.relations = [];
    for (const meta of PLDB_RELATION_FIELDS) {
      const rawIds: string = pldbStr(rec, meta.key);
      if (rawIds === '') {
        continue;
      }
      const ids: string[] = [];
      const parts: string[] = rawIds.split(' ');
      for (const p of parts) {
        if (p !== '') {
          ids.push(p);
        }
      }
      if (ids.length > 0) {
        d.relations.push({ key: meta.key, zh: meta.zh, en: meta.en, ids: ids });
      }
    }

    // has* 特性动态枚举：上游新增字段自动纳入，无需改代码。
    // 中文记录的 has* 键已整体汉化为中文键（如"垃圾回收"），存在中文特性键时
    // 直接以中文键为标签，否则回退英文 has* 键
    d.features = pldbFeatureList(rec);

    d.tokens = [];
    PldbDetailData.pushToken(d.tokens, '行注释', 'Line comment',
      pldbStr(rec, 'lineCommentToken'));
    PldbDetailData.pushToken(d.tokens, '块注释', 'Block comment',
      pldbStr(rec, 'multiLineCommentTokens'));
    PldbDetailData.pushToken(d.tokens, '字符串定界', 'String token',
      pldbStr(rec, 'stringToken'));
    PldbDetailData.pushToken(d.tokens, '打印语句', 'Print',
      pldbStr(rec, 'printToken'));
    PldbDetailData.pushToken(d.tokens, '赋值符', 'Assignment',
      pldbStr(rec, 'assignmentToken'));
    PldbDetailData.pushToken(d.tokens, '布尔字面量', 'Boolean literals',
      pldbStr(rec, 'booleanTokens'));
    PldbDetailData.pushToken(d.tokens, '引入语句', 'Import',
      pldbStr(rec, 'includeToken'));
    if (pldbHas(rec, 'isCaseSensitive')) {
      d.tokens.push({
        zh: '大小写敏感',
        en: 'Case sensitive',
        value: pldbBool(rec, 'isCaseSensitive') ? 'Yes' : 'No'
      });
    }

    d.goodreads = [];
    const goodreadsRaw: string = pldbStr(rec, 'goodreads');
    for (const cells of parsePipeRows(goodreadsRaw, 30)) {
      const title: string = cellAt(cells, 0);
      if (title === '') {
        continue;
      }
      const rating: string = cellAt(cells, 4);
      d.goodreads.push({
        title: title,
        meta: joinMeta([cellAt(cells, 1), cellAt(cells, 2),
          rating === '' ? '' : `★ ${rating}`])
      });
    }

    d.isbndb = [];
    const isbndbRaw: string = pldbStr(rec, 'isbndb');
    for (const cells of parsePipeRows(isbndbRaw, 30)) {
      const title: string = cellAt(cells, 2);
      if (title === '') {
        continue;
      }
      d.isbndb.push({
        title: title,
        meta: joinMeta([cellAt(cells, 0), cellAt(cells, 1), cellAt(cells, 3)])
      });
    }

    d.papers = [];
    const scholarRaw: string = pldbStr(rec, 'semanticScholar');
    for (const cells of parsePipeRows(scholarRaw, 30)) {
      const title: string = cellAt(cells, 1);
      if (title === '') {
        continue;
      }
      const citations: string = cellAt(cells, 3);
      d.papers.push({
        title: title,
        meta: joinMeta([cellAt(cells, 0),
          citations === '' ? '' : `cited by ${citations}`])
      });
    }

    d.news = [];
    const newsRaw: string = pldbStr(rec, 'hackerNewsDiscussions');
    for (const cells of parsePipeRows(newsRaw, 20)) {
      const title: string = cellAt(cells, 1);
      if (title === '') {
        continue;
      }
      const score: string = cellAt(cells, 7);
      const comments: string = cellAt(cells, 6);
      d.news.push({
        title: title,
        meta: joinMeta([
          score === '' ? '' : `★ ${score}`,
          comments === '' ? '' : `${comments} comments`,
          cellAt(cells, 5)]),
        url: cellAt(cells, 2)
      });
    }

    return d;
  }

  private static pushStat(list: PldbStatTile[], zh: string, en: string,
    n: number, prefix: string): void {
    if (n > 0) {
      list.push({
        zh: zh, en: en,
        value: `${prefix}${pldbFormatNum(n)}`
      });
    }
  }

  private static pushToken(list: PldbStatTile[], zh: string, en: string,
    value: string): void {
    if (value !== '') {
      list.push({ zh: zh, en: en, value: value });
    }
  }
}
