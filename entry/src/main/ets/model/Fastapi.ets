/**
 * FastAPI 官方文档数据模型（第 4 源）。
 *
 * 列表用 FastapiPageSummary（fastapi_pages 表投影）；
 * 正文为构建期预变换的紧凑 JSON（fastapi_page_body 表，键名缩为
 * t/segs/lang/…），字段与 tools/build_db.py 的 fa_transform_block
 * 一一对应，设备端 JSON.parse 后经 normalize 直接可用。
 */

// 分区（fastapi_pages.section 聚合）：教程 / 高级指南等
export interface FastapiSection {
  section: string;
  pageCount: number;
}

// 文档页摘要（列表/搜索/推荐流）
export interface FastapiPageSummary {
  id: string;             // tutorial/first-steps
  section: string;        // 教程 - 用户指南
  title: string;
  url: string;            // https://fastapi.tiangolo.com/zh/tutorial/first-steps/
  pathTitles: string[];   // 目录路径 ["FastAPI", "教程 - 用户指南", "第一步"]
  description: string;
  depth: number;          // 目录缩进层级
  sortOrder: number;
  blockCount: number;
}

export function emptyFastapiPageSummary(): FastapiPageSummary {
  return {
    id: '',
    section: '',
    title: '',
    url: '',
    pathTitles: [],
    description: '',
    depth: 0,
    sortOrder: 0,
    blockCount: 0
  };
}

// 行内 segment：t 文本 / c 行内代码 / b 粗体 / e 强调 / a 链接
export interface FastapiSeg {
  k: string;
  v: string;
  href: string;           // 仅 a 有值
}

export function emptyFastapiSeg(): FastapiSeg {
  return { k: 't', v: '', href: '' };
}

// 设备端正文块（fa_sanitize_block 规整后的统一结构，字段按需取用）
export interface FastapiBlock {
  t: string;              // h/p/code/note/det/list/table/q/hr
  level: number;          // h
  text: string;           // h/code
  lang: string;           // code
  segs: FastapiSeg[];     // p/q/list 项
  ordered: number;        // list
  items: FastapiSeg[][];  // list
  headers: string[];      // table
  rows: string[][];       // table
  summary: string;        // det
  kind: string;           // note: tip/note/warning/danger
  title: string;          // note
  blocks: FastapiBlock[]; // note/det
}

export function emptyFastapiBlock(): FastapiBlock {
  return {
    t: 'p',
    level: 0,
    text: '',
    lang: '',
    segs: [],
    ordered: 0,
    items: [],
    headers: [],
    rows: [],
    summary: '',
    kind: '',
    title: '',
    blocks: []
  };
}

export interface FastapiBody {
  blocks: FastapiBlock[];
}

export function emptyFastapiBody(): FastapiBody {
  return { blocks: [] };
}
