/**
 * OpenHarmony Kit API 数据模型（第 3 源）。
 *
 * 列表/搜索用 OhosKit / OhosDoc（ohos_docs 表投影）；
 * 正文为构建期预变换的紧凑 JSON（ohos_doc_body 表，camelCase 键），
 * 字段与 tools/build_db.py 的 transform_section / transform_api /
 * transform_error_code 一一对应，设备端 JSON.parse 后直接可用。
 */

export interface OhosKit {
  kit: string;            // apis-ipc-kit
  kitName: string;        // IPC Kit
  kitDisplay: string;     // IPC Kit（进程间通信服务）
  subsystem: string;      // Communication
  docCount: number;
}

export interface OhosDoc {
  id: string;             // apis-ipc-kit/js-apis-rpc
  kit: string;
  kitDisplay: string;
  subsystem: string;
  title: string;          // @ohos.rpc (RPC通信)
  category: string;       // ArkTS API / C API / 错误码 …
  fileType: string;       // arkts / capi / errorcode / index …
  filePrefix: string;
  isSystemApi: boolean;
  isDeprecated: boolean;
  description: string;
  importStmt: string;     // import { rpc } from '@kit.IPCKit'
  apiCount: number;
  errorCodeCount: number;
  sectionCount: number;
}

export function emptyOhosDoc(): OhosDoc {
  return {
    id: '',
    kit: '',
    kitDisplay: '',
    subsystem: '',
    title: '',
    category: '',
    fileType: '',
    filePrefix: '',
    isSystemApi: false,
    isDeprecated: false,
    description: '',
    importStmt: '',
    apiCount: 0,
    errorCodeCount: 0,
    sectionCount: 0
  };
}

// ===== 正文结构（ohos_doc_body，构建期已规整）=====

export interface OhosParam {
  name: string;
  type: string;
  required: string;
  description: string;
}

export interface OhosReturn {
  type: string;
  description: string;
}

export interface OhosErrorRef {
  code: string;
  message: string;
}

export interface OhosExample {
  lang: string;
  code: string;
}

export interface OhosApi {
  name: string;
  signature: string;
  version: string;
  since: string;
  description: string;
  path: string[];           // 所属类/模块路径，如 ["MessageSequence"]
  syscap: string;
  deprecated: number;       // 0/1
  params: OhosParam[];
  returns: OhosReturn[];
  errors: OhosErrorRef[];
  examples: OhosExample[];
}

export interface OhosTable {
  label: string;
  headers: string[];
  rows: string[][];         // 已对齐 headers（构建期消除动态键）
}

export interface OhosCodeBlock {
  label: string;
  lang: string;
  code: string;
}

export interface OhosSection {
  level: number;            // 1=简介 2=## 3=###
  heading: string;
  version: string;
  path: string[];
  text: string;
  tables: OhosTable[];
  codeBlocks: OhosCodeBlock[];
}

export interface OhosErrorCode {
  code: string;
  name: string;
  description: string;
  cause: string;
  solution: string;
}

export interface OhosDocBody {
  sections: OhosSection[];
  apis: OhosApi[];
  errorCodes: OhosErrorCode[];
}

export function emptyOhosDocBody(): OhosDocBody {
  return {
    sections: [],
    apis: [],
    errorCodes: []
  };
}
