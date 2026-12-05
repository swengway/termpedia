#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Termpedia 预置数据库构建脚本 v4（开发机执行）。

架构（用户约定的"搜索是壳、数据是芯"）：
- 业务数据按源分表：commands / languages / ohos_docs / ohos_apis，schema 与 App 端查询代码一一对应；
- 所有源经 search_doc 视图统一投影，FTS5 只对该投影建索引；
- 加新数据源 = 视图加一段 UNION ALL + 重建 fts_search，App 搜索逻辑零改动。

v4 新增（OpenHarmony 深度检索）：
- ohos_apis 方法表：每个 API 方法独立成行（标题 = 类.方法 完整名），方法名标题级可检索；
  id = doc_id || '#' || name，设备端按 '#' 拆分实现"搜索方法 → 跳转所属文档并定位"；
- ohos_docs 检索投影扩充：小节标题/正文/表格单元格/错误码说明全部入索引，
  "生命周期""权限名""错误码描述"等正文级关键词可命中所属文档。

v2 检索技术栈（为 240 万行级新数据源预留）：
1. CJK bigram 预分词（Elasticsearch CJK 分析器同款思路）：
   构建期把 title/summary/content 变换为 seg_* 列 —— CJK 连续段切重叠二元组
   （"磁盘阵列"→"磁盘 盘阵 阵列"），ASCII 词保持原样小写。
   纯确定性函数、无词典依赖，构建端(Python)与设备端(ArkTS Tokenizer.ets)双实现保持一致。
   任意 ≥2 字符子串均可由其 bigram 的 AND 召回 → 中文子串不再依赖 LIKE 全表扫。
2. 拼音索引：pypinyin 生成 py_full（全拼连写）/ py_init（首字母连写），支持 "cipan"/"cp" 检索。
3. FTS5 多列 + bm25 字段权重：title/summary 原文列（英文 unicode61 词命中）+ seg 列（中文
   bigram 命中）+ 拼音列；App 端 bm25(...) 按列加权排序。
4. 内容投影扩充：命令 content 投影拼入 synopsis/description/tldr/caveats/history，
   描述性关键词（如"复制文件"）可被检索。

每次发布数据更新时重跑本脚本，产出：
- entry/src/main/resources/rawfile/termpedia_db.zip   （两库 DEFLATE-9 压缩包，随包发布）
- entry/src/main/resources/rawfile/seed_meta.txt   （设备端指纹，变化即整库重装）

注意：本项目数据体量大，未来升级走"增量包插入旧库"路线（各行已带 content_hash），
整库 zip 仅用于首次安装/结构升级兜底。

用法：python tools/build_db.py
"""

import hashlib
import json
import os
import re
import sqlite3
import sys
import zipfile
from urllib.parse import urljoin

try:
    from pypinyin import lazy_pinyin, Style
except ImportError:
    lazy_pinyin = None
    Style = None

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, 'tools', 'data')
RAWFILE_DIR = os.path.join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile')

DB_FILES = {'en': 'termpedia_en.db', 'zh': 'termpedia_zh.db'}
# rawfile 只随包携带 zip（rawfile 在 HAP 内零压缩存储，靠 zip 把安装包压到 ~120MB 级）；
# 设备端 DbHelper 首启 getRawFd 流式拷贝 + @ohos.zlib.decompressFile 原生解压
SEED_ZIP = 'termpedia_db.zip'
CMD_JSON = {'en': 'commands.en.json', 'zh': 'commands.zh.json'}
PLDB_JSON = {'en': 'pldb_en.json', 'zh': 'pldb_zh.json'}
# 第 3 源：OpenHarmony Kit API 文档（中英文 schema 一致，id 为跨语言关联键）
OHOS_JSON = {'en': 'openharmony-kit-apis-en-pretty.json',
             'zh': 'openharmony-kit-apis-zh-pretty.json'}
# 第 4 源：FastAPI 官方文档（中英文各 89 页，id 为跨语言关联键；
# 正文 blocks 构建期预变换为设备端 camelCase JSON，含行内 segment / 嵌套折叠块）
FASTAPI_JSON = {'en': 'fastapi_docs_en.json', 'zh': 'fastapi_docs_zh.json'}
# 第 5 源：Spring Boot 官方文档（zh 296 页 4.1.1 / en 298 页 4.2.0，id 重合率 99.3%；
# 数据与 FastAPI 完全同构，差异：section 九分类、error 兜底页、应用属性大表拆分）
SPRING_JSON = {'en': 'spring_boot_docs_en.json', 'zh': 'spring_boot_docs_zh.json'}
# section 双语归一键：中英文分区名不同（附录/Appendix），按 key 聚合才能跨语言对齐，
# 「仅英文页」（en 4.2.0 多出的 2 页）在 zh 模式下靠 key 归入对应分区
SPRING_SECTION_KEYS = {
    'zh': {'入门': 'getting-started', '教程': 'tutorial', '参考文档': 'reference',
           '操作指南': 'howto', '构建工具插件': 'build-tools', 'Spring Boot CLI': 'cli',
           'API 文档': 'api', '规格说明': 'specification', '附录': 'appendix'},
    'en': {'Getting Started': 'getting-started', 'Tutorial': 'tutorial', 'Reference': 'reference',
           'How-to': 'howto', 'Build Tool Plugins': 'build-tools', 'Spring Boot CLI': 'cli',
           'API': 'api', 'Specification': 'specification', 'Appendix': 'appendix'},
}
# 应用属性页（常见应用程序属性）：19 个「名称/描述/默认值」大表拆出的独立属性表
SPRING_PROP_PAGE_ID = 'appendix/application-properties/index'

# 每源通用搜索列（构建期预计算，与 App 端 Tokenizer.ets 逐字一致）
SEARCH_COLS = """
  seg_title TEXT NOT NULL DEFAULT '',
  seg_summary TEXT NOT NULL DEFAULT '',
  seg_content TEXT NOT NULL DEFAULT '',
  py_full TEXT NOT NULL DEFAULT '',
  py_init TEXT NOT NULL DEFAULT ''
"""

COMMANDS_SCHEMA = f"""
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
  category_l3 TEXT,
  content_hash INTEGER NOT NULL DEFAULT 0,
  {SEARCH_COLS}
)"""

LANGUAGES_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS languages (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  appeared INTEGER NOT NULL DEFAULT 0,
  creators TEXT NOT NULL DEFAULT '',
  country TEXT NOT NULL DEFAULT '',
  rank INTEGER NOT NULL DEFAULT 0,
  pldb_score INTEGER NOT NULL DEFAULT 0,
  primary_tag TEXT NOT NULL DEFAULT '',
  is_language INTEGER NOT NULL DEFAULT 1,
  aka TEXT NOT NULL DEFAULT '',
  summary TEXT NOT NULL DEFAULT '',
  stars INTEGER NOT NULL DEFAULT 0,
  users_estimate INTEGER NOT NULL DEFAULT 0,
  jobs_estimate INTEGER NOT NULL DEFAULT 0,
  book_count INTEGER NOT NULL DEFAULT 0,
  content_hash INTEGER NOT NULL DEFAULT 0,
  raw TEXT NOT NULL DEFAULT '',
  {SEARCH_COLS}
)"""

# OpenHarmony Kit API 文档主表：列表页 + 搜索投影用字段（不存正文，正文在 ohos_doc_body）
OHOS_DOCS_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS ohos_docs (
  id TEXT PRIMARY KEY,
  kit TEXT NOT NULL,
  kit_name TEXT NOT NULL,
  kit_display TEXT NOT NULL,
  subsystem TEXT NOT NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL,
  file_type TEXT NOT NULL,
  file_prefix TEXT NOT NULL,
  is_system_api INTEGER NOT NULL DEFAULT 0,
  is_deprecated INTEGER NOT NULL DEFAULT 0,
  description TEXT NOT NULL DEFAULT '',
  import_stmt TEXT NOT NULL DEFAULT '',
  api_count INTEGER NOT NULL DEFAULT 0,
  error_code_count INTEGER NOT NULL DEFAULT 0,
  section_count INTEGER NOT NULL DEFAULT 0,
  api_terms TEXT NOT NULL DEFAULT '',
  content_hash INTEGER NOT NULL DEFAULT 0,
  {SEARCH_COLS}
)"""

# OpenHarmony 文档正文：构建期预变换为设备端友好结构（表格 rows 对齐 headers 为 string[][]，
# 避免 ArkTS 解析动态键对象）；raw_markdown 剥离（结构化字段已覆盖渲染需求）
OHOS_BODY_SCHEMA = """
CREATE TABLE IF NOT EXISTS ohos_doc_body (
  doc_id TEXT PRIMARY KEY,
  body TEXT NOT NULL
)"""

# OpenHarmony 接口方法表（v4）：每个 API 方法一行，方法名可被标题级检索。
# id = doc_id || '#' || name 保证同文档多方法各自独立成行（FTS 去重键）。
# 设备端不直接查询本表（方法详情渲染走 ohos_doc_body.apis），仅为 search_doc 视图第 4 段服务。
OHOS_APIS_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS ohos_apis (
  id TEXT PRIMARY KEY,
  doc_id TEXT NOT NULL,
  kit_display TEXT NOT NULL,
  doc_title TEXT NOT NULL,
  full_name TEXT NOT NULL,
  name TEXT NOT NULL,
  signature TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  {SEARCH_COLS}
)"""

# FastAPI 文档页列表表：目录/搜索/推荐流投影用字段（正文在 fastapi_page_body）
FASTAPI_PAGES_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS fastapi_pages (
  id TEXT PRIMARY KEY,
  section TEXT NOT NULL,
  title TEXT NOT NULL,
  url TEXT NOT NULL DEFAULT '',
  path_json TEXT NOT NULL DEFAULT '[]',
  description TEXT NOT NULL DEFAULT '',
  content_text TEXT NOT NULL DEFAULT '',
  depth INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  block_count INTEGER NOT NULL DEFAULT 0,
  content_hash INTEGER NOT NULL DEFAULT 0,
  {SEARCH_COLS}
)"""

# FastAPI 文档正文：构建期预变换的块序列 JSON（camelCase，结构可信，设备端 JSON.parse 直接用）
FASTAPI_BODY_SCHEMA = """
CREATE TABLE IF NOT EXISTS fastapi_page_body (
  page_id TEXT PRIMARY KEY,
  body TEXT NOT NULL
)"""

# Spring Boot 文档页列表表：与 fastapi_pages 同构，多 section_key（双语分区归一键）与
# has_error（Javadoc 兜底页标记，共 4 页，前端弱化展示）
SPRING_PAGES_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS spring_pages (
  id TEXT PRIMARY KEY,
  section TEXT NOT NULL,
  section_key TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL,
  url TEXT NOT NULL DEFAULT '',
  path_json TEXT NOT NULL DEFAULT '[]',
  description TEXT NOT NULL DEFAULT '',
  content_text TEXT NOT NULL DEFAULT '',
  depth INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  block_count INTEGER NOT NULL DEFAULT 0,
  has_error INTEGER NOT NULL DEFAULT 0,
  content_hash INTEGER NOT NULL DEFAULT 0,
  {SEARCH_COLS}
)"""

# Spring Boot 文档正文表（与 fastapi_page_body 同构）
SPRING_BODY_SCHEMA = """
CREATE TABLE IF NOT EXISTS spring_page_body (
  page_id TEXT PRIMARY KEY,
  body TEXT NOT NULL
)"""

# Spring Boot 应用属性表：常见应用程序属性页 19 个大表逐行拆出（高频查询场景）
SPRING_PROPERTY_SCHEMA = """
CREATE TABLE IF NOT EXISTS spring_property (
  name TEXT PRIMARY KEY,
  description TEXT NOT NULL DEFAULT '',
  default_value TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0
)"""

# 搜索统一投影视图：七元组 + 预计算搜索列。
# 加新数据源时在此追加一段 UNION ALL，App 端搜索 SQL 不需要任何改动。
SEARCH_DOC_VIEW = """
CREATE VIEW search_doc AS
SELECT id AS doc_id,
       'cmd' AS source,
       name AS title,
       tagline AS summary,
       id || ' ' || name || ' ' || tagline || ' ' || COALESCE(synopsis, '') || ' '
         || COALESCE(description, '') || ' ' || COALESCE(tldr, '') || ' '
         || COALESCE(caveats, '') || ' ' || COALESCE(history, '') AS content,
       seg_title, seg_summary, seg_content, py_full, py_init,
       category AS group1,
       category_l2 AS group2,
       category_l3 AS group3
FROM commands
UNION ALL
SELECT id,
       'pldb',
       name,
       summary,
       id || ' ' || name || ' ' || aka || ' ' || creators || ' ' || country || ' ' || summary,
       seg_title, seg_summary, seg_content, py_full, py_init,
       primary_tag,
       '',
       ''
FROM languages
UNION ALL
SELECT id,
       'ohos',
       title,
       description,
       id || ' ' || title || ' ' || description || ' ' || import_stmt || ' '
         || kit_display || ' ' || subsystem || ' ' || api_terms,
       seg_title, seg_summary, seg_content, py_full, py_init,
       kit_display,
       category,
       subsystem
FROM ohos_docs
UNION ALL
SELECT doc_id || '#' || name,
       'ohos_api',
       full_name,
       description,
       full_name || ' ' || name || ' ' || signature || ' ' || description || ' '
         || doc_title || ' ' || kit_display,
       seg_title, seg_summary, seg_content, py_full, py_init,
       kit_display,
       doc_title,
       ''
FROM ohos_apis
UNION ALL
SELECT id,
        'fastapi',
        title,
        description,
        id || ' ' || title || ' ' || section || ' ' || REPLACE(path_json, '"', ' ') || ' '
          || description || ' ' || content_text,
        seg_title, seg_summary, seg_content, py_full, py_init,
        section,
        '',
        ''
FROM fastapi_pages
UNION ALL
SELECT id,
        'spring',
        title,
        description,
        id || ' ' || title || ' ' || section || ' ' || REPLACE(path_json, '"', ' ') || ' '
          || description || ' ' || content_text,
        seg_title, seg_summary, seg_content, py_full, py_init,
        section,
        '',
        ''
FROM spring_pages"""

# FTS5 唯一聚合表：列序与 App 端 SearchRepository 的 bm25 权重表一一对应。
# - title/summary：原文列，英文词（unicode61）可命中；
# - content：原文投影，UNINDEXED 仅存储（App 端 snippet 提取用）；
# - seg_*：bigram 变换列，中文子串召回的主力；
# - py_*：拼音列，"cipan"/"cp" 检索。
FTS_SEARCH = """
CREATE VIRTUAL TABLE fts_search USING fts5(
  doc_id UNINDEXED,
  source UNINDEXED,
  title,
  summary,
  content UNINDEXED,
  seg_title,
  seg_summary,
  seg_content,
  py_full,
  py_init,
  group1 UNINDEXED,
  group2 UNINDEXED,
  group3 UNINDEXED,
  tokenize = "unicode61 remove_diacritics 2"
)"""


def is_cjk(ch: str) -> bool:
    """CJK 表意文字/假名/谚文（与 App 端 Tokenizer.isCjkCode 一致）。"""
    cp = ord(ch)
    return (0x4E00 <= cp <= 0x9FFF or 0x3400 <= cp <= 0x4DBF
            or 0xF900 <= cp <= 0xFAFF or 0x20000 <= cp <= 0x2EBEF
            or 0x30000 <= cp <= 0x3134A
            or 0x3040 <= cp <= 0x30FF
            or 0xAC00 <= cp <= 0xD7AF)


def is_ascii_alnum(ch: str) -> bool:
    cp = ord(ch)
    return (48 <= cp <= 57) or (65 <= cp <= 90) or (97 <= cp <= 122)


def seg_tokenize(text: str) -> str:
    """bigram 变换：CJK 连续段 → 重叠二元组；ASCII 字母数字段 → 小写词。
    与 App 端 Tokenizer.tokenize 逐字一致，其余字符均为分隔符。"""
    tokens = []
    cjk_run = []
    word = []

    def flush_cjk():
        n = len(cjk_run)
        if n == 1:
            tokens.append(cjk_run[0])
        elif n >= 2:
            for i in range(n - 1):
                tokens.append(cjk_run[i] + cjk_run[i + 1])
        del cjk_run[:]

    def flush_word():
        if word:
            tokens.append(''.join(word))
            del word[:]

    for ch in text:
        if is_cjk(ch):
            flush_word()
            cjk_run.append(ch)
        elif is_ascii_alnum(ch):
            flush_cjk()
            word.append(ch.lower())
        else:
            flush_cjk()
            flush_word()
    flush_cjk()
    flush_word()
    return ' '.join(tokens)


def pinyin_cols(title: str, summary: str):
    """全拼连写 + 首字母连写（title+summary），无 CJK 时返回空串。"""
    if lazy_pinyin is None:
        raise RuntimeError('缺少 pypinyin：pip install pypinyin 后重跑')
    text = (title + ' ' + summary).strip()
    if not any(is_cjk(ch) for ch in text):
        return '', ''
    full = ''.join(lazy_pinyin(text, style=Style.NORMAL, errors='ignore')).lower()
    init = ''.join(lazy_pinyin(text, style=Style.FIRST_LETTER, errors='ignore')).lower()
    return full, init


def search_cols_for(title: str, summary: str, content: str):
    """按 (title, summary, content) 计算该行的 5 个搜索列。"""
    py_full, py_init = pinyin_cols(title, summary)
    return (
        seg_tokenize(title),
        seg_tokenize(summary),
        seg_tokenize(content),
        py_full,
        py_init,
    )


def fnv1a(text: str) -> int:
    """与 App 端 DbHelper.hashString 完全一致的 FNV-1a 32 位（有符号存储）。"""
    h = 0x811C9DC5
    for ch in text:
        h = (h ^ ord(ch)) & 0xFFFFFFFF
        h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) & 0xFFFFFFFF
    return h - 0x100000000 if h >= 0x80000000 else h


def scan_top_level_objects(text: str):
    """扫描 JSON 数组的顶层对象原文区间，保留 raw 原文（与 App 端扫描逻辑一致）。"""
    ranges = []
    depth = 0
    in_string = False
    escaped = False
    start = -1
    for i, ch in enumerate(text):
        code = ord(ch)
        if in_string:
            if escaped:
                escaped = False
            elif code == 92:
                escaped = True
            elif code == 34:
                in_string = False
            continue
        if code == 34:
            in_string = True
        elif code == 123:  # {
            if depth == 0:
                start = i
            depth += 1
        elif code == 125:  # }
            if depth > 0:
                depth -= 1
                if depth == 0 and start >= 0:
                    ranges.append((start, i + 1))
                    start = -1
    return ranges


def compact(value) -> str:
    """与 JS JSON.stringify 一致的无空格序列化（tldr 等子结构入库存档格式）。"""
    if value is None:
        return '[]'
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'))


def pldb_str(rec: dict, key: str) -> str:
    v = rec.get(key)
    return v if isinstance(v, str) else ''


def pldb_num(rec: dict, key: str) -> int:
    v = rec.get(key)
    if isinstance(v, bool):
        return 1 if v else 0
    if isinstance(v, (int, float)):
        return int(v)
    if isinstance(v, str):
        try:
            return int(float(v))
        except ValueError:
            return 0
    return 0


def pldb_bool(rec: dict, key: str) -> bool:
    v = rec.get(key)
    if isinstance(v, bool):
        return v
    if isinstance(v, str):
        return v.lower() == 'true'
    return False


def insert_commands(conn: sqlite3.Connection, path: str):
    with open(path, 'r', encoding='utf-8') as f:
        text = f.read()
    ranges = scan_top_level_objects(text)
    rows = []
    seen = set()
    for start, end in ranges:
        raw_text = text[start:end]
        try:
            item = json.loads(raw_text)
        except json.JSONDecodeError:
            continue
        cmd_id = item.get('id')
        if not isinstance(cmd_id, str) or cmd_id == '' or cmd_id in seen:
            continue
        seen.add(cmd_id)
        name = item.get('name') if isinstance(item.get('name'), str) else ''
        tagline = item.get('tagline') if isinstance(item.get('tagline'), str) else ''
        synopsis = item.get('synopsis') if isinstance(item.get('synopsis'), str) else ''
        description = item.get('description') if isinstance(item.get('description'), str) else ''
        tldr = compact(item.get('tldr'))
        caveats = item.get('caveats') if isinstance(item.get('caveats'), str) else ''
        history = item.get('history') if isinstance(item.get('history'), str) else ''
        content_proj = ' '.join(x for x in (cmd_id, name, tagline, synopsis, description,
                                            tldr, caveats, history) if x)
        rows.append((
            cmd_id,
            name,
            tagline,
            synopsis,
            description,
            tldr,
            compact(item.get('parameters')),
            compact(item.get('exitStatus')),
            compact(item.get('files')),
            caveats,
            history,
            compact(item.get('install')),
            compact(item.get('seeAlso')),
            item.get('packagesUpdated') if isinstance(item.get('packagesUpdated'), str) else '',
            item.get('category') if isinstance(item.get('category'), str) else '',
            item.get('category_l2') if isinstance(item.get('category_l2'), str) else '',
            item.get('category_l3') if isinstance(item.get('category_l3'), str) else '',
            fnv1a(raw_text),
            *search_cols_for(name, tagline, content_proj),
        ))
    conn.executemany(
        'INSERT OR REPLACE INTO commands (id, name, tagline, synopsis, description, tldr, parameters, '
        'exit_status, files, caveats, history, install, see_also, packages_updated, category, '
        'category_l2, category_l3, content_hash, '
        'seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        rows)
    return len(rows)


def insert_languages(conn: sqlite3.Connection, path: str):
    with open(path, 'r', encoding='utf-8') as f:
        text = f.read()
    ranges = scan_top_level_objects(text)
    rows = []
    seen = set()
    for start, end in ranges:
        raw_text = text[start:end]
        try:
            rec = json.loads(raw_text)
        except json.JSONDecodeError:
            continue
        rec_id = pldb_str(rec, 'id')
        if rec_id == '' or rec_id in seen:
            continue
        seen.add(rec_id)
        summary = pldb_str(rec, 'githubRepo_description')
        if summary == '':
            summary = pldb_str(rec, 'wikipedia_summary')
        name = pldb_str(rec, 'name')
        if name == '':
            name = rec_id
        aka = pldb_str(rec, 'aka')
        creators = pldb_str(rec, 'creators')
        country = pldb_str(rec, 'country')
        content_proj = ' '.join(x for x in (rec_id, name, aka, creators, country, summary) if x)
        rows.append((
            rec_id,
            name,
            pldb_num(rec, 'appeared'),
            creators,
            country,
            pldb_num(rec, 'rank'),
            pldb_num(rec, 'pldbScore'),
            pldb_str(rec, 'primaryTag'),
            1 if pldb_bool(rec, 'isLanguage') else 0,
            aka,
            summary,
            pldb_num(rec, 'githubRepo_stars'),
            pldb_num(rec, 'numberOfUsersEstimate'),
            pldb_num(rec, 'numberOfJobsEstimate'),
            pldb_num(rec, 'bookCount'),
            fnv1a(raw_text),
            raw_text,
            *search_cols_for(name, summary, content_proj),
        ))
    conn.executemany(
        'INSERT OR REPLACE INTO languages (id, name, appeared, creators, country, rank, pldb_score, '
        'primary_tag, is_language, aka, summary, stars, users_estimate, jobs_estimate, book_count, '
        'content_hash, raw, seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        rows)
    return len(rows)


# ===== OpenHarmony Kit API 文档（第 3 源） =====

def ohos_str(v) -> str:
    return v if isinstance(v, str) else ''


def ohos_bool(v) -> bool:
    return v is True or (isinstance(v, str) and v.lower() == 'true')


def ohos_str_list(v) -> list:
    if not isinstance(v, list):
        return []
    return [x for x in v if isinstance(x, str)]


def ohos_cell(row: dict, header: str) -> str:
    v = row.get(header)
    if isinstance(v, str):
        return v
    if v is None:
        return ''
    return str(v)


def transform_table(t: dict) -> dict:
    headers = [h if isinstance(h, str) else '' for h in (t.get('headers') or [])]
    rows = []
    for r in (t.get('rows') or []):
        if isinstance(r, dict):
            rows.append([ohos_cell(r, h) for h in headers])
        else:
            rows.append([''] * len(headers))
    return {'label': ohos_str(t.get('label')), 'headers': headers, 'rows': rows}


def transform_section(s: dict) -> dict:
    return {
        'level': s.get('level') if isinstance(s.get('level'), int) else 1,
        'heading': ohos_str(s.get('heading')),
        'version': ohos_str(s.get('version')),
        'path': ohos_str_list(s.get('path')),
        'text': ohos_str(s.get('text')),
        'tables': [transform_table(t) for t in (s.get('tables') or []) if isinstance(t, dict)],
        'codeBlocks': [{'label': ohos_str(c.get('label')), 'lang': ohos_str(c.get('lang')),
                        'code': ohos_str(c.get('code'))}
                       for c in (s.get('code_blocks') or []) if isinstance(c, dict)],
    }


def transform_api(a: dict) -> dict:
    def kv_list(items: list, keys: list) -> list:
        out = []
        for it in items:
            if isinstance(it, dict):
                out.append({k: ohos_str(it.get(k)) for k in keys})
        return out

    return {
        'name': ohos_str(a.get('name')),
        'signature': ohos_str(a.get('signature')),
        'version': ohos_str(a.get('version')),
        'since': ohos_str(a.get('since')),
        'description': ohos_str(a.get('description')),
        'path': ohos_str_list(a.get('path')),
        'syscap': ohos_str(a.get('syscap')),
        'deprecated': 1 if ohos_bool(a.get('deprecated')) else 0,
        'params': kv_list(a.get('params') or [], ['name', 'type', 'required', 'description']),
        'returns': kv_list(a.get('returns') or [], ['type', 'description']),
        'errors': kv_list(a.get('errors') or [], ['code', 'message']),
        'examples': kv_list(a.get('examples') or [], ['lang', 'code']),
    }


def transform_error_code(e: dict) -> dict:
    code = e.get('code')
    if not isinstance(code, str):
        code = '' if code is None else str(code)
    return {
        'code': code,
        'name': ohos_str(e.get('name')),
        'description': ohos_str(e.get('description')),
        'cause': ohos_str(e.get('cause')),
        'solution': ohos_str(e.get('solution')),
    }


def insert_ohos(conn: sqlite3.Connection, path: str):
    """第 3 源：OpenHarmony Kit API 文档。ohos_docs（列表/搜索）+ ohos_doc_body（正文）
    + ohos_apis（方法级检索行，v4）。raw_markdown 剥离；表格 rows 对齐 headers 转为
    string[][]，规避设备端动态键解析。"""
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    documents = data.get('documents') if isinstance(data, dict) else None
    if not isinstance(documents, list):
        print(f'警告：{path} 缺少 documents 数组', file=sys.stderr)
        return 0, 0, 0

    doc_rows = []
    body_rows = []
    api_rows = []
    seen = set()
    for doc in documents:
        if not isinstance(doc, dict):
            continue
        doc_id = ohos_str(doc.get('id'))
        if doc_id == '' or doc_id in seen:
            continue
        seen.add(doc_id)

        apis = [transform_api(a) for a in (doc.get('apis') or []) if isinstance(a, dict)]
        sections = [transform_section(s) for s in (doc.get('sections') or []) if isinstance(s, dict)]
        error_codes = [transform_error_code(e) for e in (doc.get('error_codes') or []) if isinstance(e, dict)]

        # 检索投影：接口全名（类.方法）+ 签名，接口名可直接检索到所属文档
        api_terms = []
        for a in apis:
            prefix = '.'.join(a['path'])
            full = (prefix + '.' if prefix else '') + a['name']
            if full:
                api_terms.append(full)
            if a['signature']:
                api_terms.append(a['signature'])
        api_terms_text = ' '.join(api_terms)

        # 正文检索投影（v4）：小节标题 + 正文段落 + 表格单元格 + 错误码说明全部入索引，
        # "生命周期""错误码描述""权限名"等正文级关键词可命中所属文档
        sec_parts = []
        for s in sections:
            if s['heading']:
                sec_parts.append(s['heading'])
            if s['text']:
                sec_parts.append(s['text'])
            for tbl in s['tables']:
                for row in tbl['rows']:
                    cells = ' '.join(c for c in row if c)
                    if cells:
                        sec_parts.append(cells)
        err_parts = []
        for e in error_codes:
            et = ' '.join(x for x in (e['code'], e['name'], e['description'],
                                      e['cause'], e['solution']) if x)
            if et:
                err_parts.append(et)

        description = ohos_str(doc.get('description'))
        title = ohos_str(doc.get('title'))
        import_stmt = ohos_str(doc.get('import'))
        kit_display = ohos_str(doc.get('kit_display'))
        subsystem = ohos_str(doc.get('subsystem'))
        sec_text = ' '.join(sec_parts)
        err_text = ' '.join(err_parts)
        content_proj = ' '.join(x for x in (doc_id, title, description, import_stmt,
                                            kit_display, subsystem, api_terms_text,
                                            sec_text, err_text) if x)

        doc_rows.append((
            doc_id,
            ohos_str(doc.get('kit')),
            ohos_str(doc.get('kit_name')),
            kit_display,
            subsystem,
            title,
            ohos_str(doc.get('category')),
            ohos_str(doc.get('file_type')),
            ohos_str(doc.get('file_prefix')),
            1 if ohos_bool(doc.get('is_system_api')) else 0,
            1 if ohos_bool(doc.get('is_deprecated')) else 0,
            description,
            import_stmt,
            len(apis),
            len(error_codes),
            len(sections),
            api_terms_text,
            fnv1a(doc_id),
            *search_cols_for(title, description, content_proj),
        ))
        body_rows.append((doc_id, compact({
            'sections': sections,
            'apis': apis,
            'errorCodes': error_codes,
        })))

        # 方法级检索行（v4）：标题 = 完整方法名（类.方法），方法名标题级可检索
        for a in apis:
            if a['name'] == '':
                continue
            prefix = '.'.join(a['path'])
            full = (prefix + '.' if prefix else '') + a['name']
            api_content = ' '.join(x for x in (full, a['name'], a['signature'],
                                               a['description'], title, kit_display) if x)
            api_rows.append((
                doc_id + '#' + a['name'],
                doc_id,
                kit_display,
                title,
                full,
                a['name'],
                a['signature'],
                a['description'],
                *search_cols_for(full, a['description'], api_content),
            ))

    conn.executemany(
        'INSERT OR REPLACE INTO ohos_docs (id, kit, kit_name, kit_display, subsystem, title, '
        'category, file_type, file_prefix, is_system_api, is_deprecated, description, import_stmt, '
        'api_count, error_code_count, section_count, api_terms, content_hash, '
        'seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        doc_rows)
    conn.executemany(
        'INSERT OR REPLACE INTO ohos_doc_body (doc_id, body) VALUES (?,?)',
        body_rows)
    conn.executemany(
        'INSERT OR REPLACE INTO ohos_apis (id, doc_id, kit_display, doc_title, full_name, '
        'name, signature, description, '
        'seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        api_rows)
    return len(doc_rows), sum(len(r[1]) for r in body_rows), len(api_rows)


# ===== FastAPI 官方文档（第 4 源） =====
#
# 源数据（crawler 产出）blocks 共 10 种类型；构建期统一变换为设备端块序列：
#   heading    → {t:'h', level, text}
#   paragraph  → {t:'p', segs:[…]}          行内 html → segment 序列
#   code       → {t:'code', lang, text}
#   admonition → {t:'note', kind, title, blocks:[…]}   内层 html 递归解析
#   details    → {t:'det', summary, blocks:[…]}        内层 html 递归解析
#   list       → {t:'list', ordered, items:[[segs],…]}
#   table      → {t:'table', headers, rows}
#   quote      → {t:'q', segs:[…]}
#   hr         → {t:'hr'}
#   html       → 跳过（截图容器，应用无网络权限不加载外链图片）
# 行内 segment（段落内行内标签）：t 文本 / c 行内代码 / b 粗体 / e 强调 / a 链接(href)。
# <img> 一律跳过（外链图片离线不可用）。
# 设备端（FastapiDocPage）遍历 blocks 按 t 分发渲染，中英 blocks 数量不同、按页整体切换语言。

from html.parser import HTMLParser


def fa_str(v) -> str:
    return v if isinstance(v, str) else ''


class FaInlineParser(HTMLParser):
    """行内 HTML → segment 列表。style 栈记录嵌套行内标签（a>code 等取最内层样式），
    <br> 换行入文本，<img> 跳过，未知标签透明。"""

    INLINE_TAGS = ('code', 'strong', 'b', 'em', 'i', 'a')

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.segs = []
        self.style = []   # [(tag, href)]
        self.buf = []

    def _top_style(self):
        for tag, _href in reversed(self.style):
            if tag == 'a':
                return 'a'
            if tag in ('code',):
                return 'c'
            if tag in ('strong', 'b'):
                return 'b'
            if tag in ('em', 'i'):
                return 'e'
        return 't'

    def _top_href(self):
        for tag, href in reversed(self.style):
            if tag == 'a':
                return href
        return ''

    def _flush(self):
        text = ''.join(self.buf)
        del self.buf[:]
        if text == '':
            return
        kind = self._top_style()
        seg = {'k': kind, 'v': text}
        if kind == 'a':
            seg['href'] = self._top_href()
        self.segs.append(seg)

    def handle_starttag(self, tag, attrs):
        if tag in self.INLINE_TAGS:
            self._flush()
            href = ''
            if tag == 'a':
                href = dict(attrs).get('href') or ''
            self.style.append((tag, href))
        elif tag == 'br':
            self.buf.append('\n')

    def handle_endtag(self, tag):
        if tag in self.INLINE_TAGS:
            self._flush()
            # 从栈顶向下找最近一个同名标签，连同其上的未闭合内层标签一起弹出（容错）
            for i in range(len(self.style) - 1, -1, -1):
                if self.style[i][0] == tag:
                    del self.style[i:]
                    return

    def handle_data(self, data):
        self.buf.append(data)


def fa_inline_segs(html: str, fallback_text: str = '') -> list:
    """行内 html → segs；解析结果为空时回退纯文本（或空列表）。"""
    try:
        p = FaInlineParser()
        p.feed(html)
        p.close()
        p._flush()
        if p.segs:
            return p.segs
    except Exception:
        pass
    text = fallback_text.strip()
    return [{'k': 't', 'v': text}] if text else []


def fa_pre_language(attrs) -> str:
    cls = dict(attrs).get('class') or ''
    for part in cls.split():
        if part.startswith('language-'):
            return part[len('language-'):]
    return ''


class FaBlockParser(HTMLParser):
    """块级 HTML → 设备端块序列（admonition / details 内层递归解析用）。
    单遍解析：块级标签开新块上下文，行内文本走 FaInlineParser 同款 segment 累积逻辑；
    支持 p / pre>code / ul,ol / table / blockquote / hr / div.admonition / details，
    div/span 等容器透明，input/label/img 跳过。"""

    INLINE_TAGS = ('code', 'strong', 'b', 'em', 'i', 'a')

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.blocks = []          # 根块序列
        # 上下文栈：每项为 dict(type=…)，根级文本落到隐式段落上下文
        self.ctx = [{'type': 'root', 'blocks': self.blocks}]
        self.style = []           # 行内样式栈 [(tag, href)]
        self.buf = []             # 行内文本缓冲（当前隐式/显式段落）
        self.div_stack = []       # 每个 <div> 是否为 admonition 容器（配对闭合用）

    # ----- 当前上下文辅助 -----

    def _cur(self):
        return self.ctx[-1]

    def _cur_blocks(self):
        for c in reversed(self.ctx):
            if 'blocks' in c:
                return c['blocks']
        return self.blocks

    def _top_style(self):
        for tag, _href in reversed(self.style):
            if tag == 'a':
                return 'a'
            if tag == 'code':
                return 'c'
            if tag in ('strong', 'b'):
                return 'b'
            if tag in ('em', 'i'):
                return 'e'
        return 't'

    def _top_href(self):
        for tag, href in reversed(self.style):
            if tag == 'a':
                return href
        return ''

    def _has_seg_target(self):
        for c in reversed(self.ctx):
            if c['type'] in ('p', 'quote', 'cell', 'li', 'summary', 'admonition_title'):
                return True
        return False

    def _flush_inline(self):
        """行内缓冲 → 追加 segs 到当前 seg 目标（段落/引用/单元格/列表项/summary/title）。"""
        text = ''.join(self.buf)
        del self.buf[:]
        if text == '':
            return
        if not self._has_seg_target() and text.strip() == '':
            return  # 块级容器之间的纯空白：不生成隐式段落
        kind = self._top_style()
        seg = {'k': kind, 'v': text}
        if kind == 'a':
            seg['href'] = self._top_href()
        self._seg_target().append(seg)

    def _seg_target(self):
        for c in reversed(self.ctx):
            if c['type'] in ('p', 'quote', 'cell', 'li', 'summary', 'admonition_title'):
                return c['segs']
        # 根级行内文本：落到隐式段落
        para = {'type': 'p', 'segs': [], 'implicit': 1}
        self._cur_blocks().append(para)
        self.ctx.append(para)
        return para['segs']

    def _push_para(self):
        self._flush_inline()
        # 根级下先关闭未闭合的隐式段落上下文
        while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
            self.ctx.pop()
        para = {'type': 'p', 'segs': []}
        self._cur_blocks().append(para)
        self.ctx.append(para)

    def _pop_ctx(self, ctype):
        self._flush_inline()
        for i in range(len(self.ctx) - 1, -1, -1):
            if self.ctx[i]['type'] == ctype:
                del self.ctx[i:]
                return

    # ----- 标签处理 -----

    def handle_starttag(self, tag, attrs):
        ad = dict(attrs)
        cls = ad.get('class') or ''
        if tag in self.INLINE_TAGS:
            self._flush_inline()
            href = ''
            if tag == 'a':
                href = ad.get('href') or ''
            self.style.append((tag, href))
        elif tag == 'br':
            self.buf.append('\n')
        elif tag == 'p':
            if 'admonition-title' in cls.split():
                # admonition 标题段：<p class="admonition-title">…
                title = {'type': 'admonition_title', 'segs': []}
                self.ctx.append(title)
            elif self._cur()['type'] in ('li', 'cell', 'summary', 'quote', 'admonition_title'):
                pass  # 列表项/单元格/summary 内部的 p：透明，文本并入当前 seg 目标
            else:
                self._push_para()
        elif tag == 'pre':
            self._flush_inline()
            while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
                self.ctx.pop()
            code = {'type': 'pre', 'lang': fa_pre_language(attrs), 'text': []}
            self._cur_blocks().append(code)
            self.ctx.append(code)
        elif tag in ('ul', 'ol'):
            self._flush_inline()
            while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
                self.ctx.pop()
            blk = {'type': 'list', 'ordered': 1 if tag == 'ol' else 0, 'items': []}
            self._cur_blocks().append(blk)
            self.ctx.append(blk)
        elif tag == 'li':
            self._flush_inline()
            item = {'type': 'li', 'segs': []}
            for c in reversed(self.ctx):
                if c['type'] == 'list':
                    c['items'].append(item['segs'])
                    break
            self.ctx.append(item)
        elif tag == 'table':
            self._flush_inline()
            while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
                self.ctx.pop()
            blk = {'type': 'table', 'headers': [], 'rows': [], 'row': None, 'cell': None,
                   'cell_header': 0}
            self._cur_blocks().append(blk)
            self.ctx.append(blk)
        elif tag == 'tr':
            for c in reversed(self.ctx):
                if c['type'] == 'table':
                    c['row'] = []
                    break
        elif tag in ('th', 'td'):
            for c in reversed(self.ctx):
                if c['type'] == 'table':
                    if c['row'] is None:
                        c['row'] = []
                    if tag == 'th':
                        c['cell_header'] = 1
                    cell = {'type': 'cell', 'segs': []}
                    c['cell'] = cell
                    self.ctx.append(cell)
                    break
        elif tag == 'blockquote':
            self._flush_inline()
            blk = {'type': 'quote', 'segs': []}
            self._cur_blocks().append(blk)
            self.ctx.append(blk)
        elif tag == 'hr':
            self._flush_inline()
            self._cur_blocks().append({'type': 'hr'})
        elif tag == 'details':
            self._flush_inline()
            while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
                self.ctx.pop()
            blk = {'type': 'details', 'summary': '', 'blocks': []}
            self._cur_blocks().append(blk)
            self.ctx.append(blk)
        elif tag == 'summary':
            self._flush_inline()
            summ = {'type': 'summary', 'segs': []}
            self.ctx.append(summ)
        elif tag == 'div':
            is_adv = 'admonition' in cls.split()
            self.div_stack.append(is_adv)
            if is_adv:
                self._flush_inline()
                while self.ctx[-1]['type'] == 'p' and 'implicit' in self.ctx[-1]:
                    self.ctx.pop()
                kind = ''
                for part in cls.split():
                    if part != 'admonition':
                        kind = part
                        break
                blk = {'type': 'admonition', 'kind': kind, 'title': '', 'blocks': []}
                self._cur_blocks().append(blk)
                self.ctx.append(blk)
        elif tag in ('input', 'img'):
            pass  # tabbed-set 单选控件 / 外链图片：跳过（label 文本保留为小节题注段落）
        # span/abbr/dfn 等其余标签：透明容器，不建上下文

    def handle_endtag(self, tag):
        if tag in self.INLINE_TAGS:
            self._flush_inline()
            for i in range(len(self.style) - 1, -1, -1):
                if self.style[i][0] == tag:
                    del self.style[i:]
                    return
        elif tag == 'p':
            if self._cur()['type'] == 'admonition_title':
                self._flush_inline()
                # 标题段闭合：拼回所属 admonition 的 title
                for c in reversed(self.ctx):
                    if c['type'] == 'admonition':
                        c['title'] = ''.join(s['v'] for s in self.ctx[-1]['segs']).strip()
                        break
                self._pop_ctx('admonition_title')
            elif self._cur()['type'] == 'p':
                self._pop_ctx('p')
            # 其余情况：li/cell 内的透明 p 闭合，忽略
        elif tag == 'pre':
            self._pop_ctx('pre')
        elif tag in ('ul', 'ol'):
            self._pop_ctx('list')
        elif tag == 'li':
            self._pop_ctx('li')
        elif tag == 'table':
            self._pop_ctx('table')
        elif tag == 'tr':
            for c in reversed(self.ctx):
                if c['type'] == 'table':
                    if c['row'] is not None:
                        cells = [''.join(s['v'] for s in segs).strip() for segs in c['row']]
                        if c['cell_header']:
                            c['headers'] = cells
                        else:
                            c['rows'].append(cells)
                        c['row'] = None
                        c['cell_header'] = 0
                    break
        elif tag in ('th', 'td'):
            if self._cur()['type'] == 'cell':
                cell = self.ctx.pop()
                for c in reversed(self.ctx):
                    if c['type'] == 'table':
                        if c['cell'] is cell:
                            c['row'].append(cell['segs'])
                            c['cell'] = None
                        break
        elif tag == 'blockquote':
            self._pop_ctx('quote')
        elif tag == 'details':
            self._pop_ctx('details')
        elif tag == 'summary':
            if self._cur()['type'] == 'summary':
                self._flush_inline()
                summ = self.ctx.pop()
                for c in reversed(self.ctx):
                    if c['type'] == 'details':
                        c['summary'] = ''.join(s['v'] for s in summ['segs']).strip()
                        break
        elif tag == 'div':
            if self.div_stack:
                was_adv = self.div_stack.pop()
                if was_adv:
                    # admonition 容器自己的 </div>（内层 div 已在栈上配对抵消）
                    self._pop_ctx('admonition')

    def handle_data(self, data):
        if self._cur()['type'] == 'pre':
            self._cur()['text'].append(data)
        else:
            self.buf.append(data)


def fa_segs_text(segs: list) -> str:
    return ''.join(s.get('v') or '' for s in segs)


def fa_finish_block(blk: dict) -> dict:
    """解析器内部上下文 → 设备端块 JSON（键名缩为 t/segs/lang/…）。"""
    t = blk['type']
    if t == 'p' or t == 'quote':
        return {'t': 'p' if t == 'p' else 'q', 'segs': blk['segs']}
    if t == 'pre':
        return {'t': 'code', 'lang': blk['lang'], 'text': ''.join(blk['text'])}
    if t == 'list':
        return {'t': 'list', 'ordered': blk['ordered'], 'items': blk['items']}
    if t == 'table':
        return {'t': 'table', 'headers': blk['headers'], 'rows': blk['rows']}
    if t == 'hr':
        return {'t': 'hr'}
    if t == 'details':
        return {'t': 'det', 'summary': blk['summary'],
                'blocks': [fa_finish_block(b) for b in blk['blocks']]}
    if t == 'admonition':
        return {'t': 'note', 'kind': blk['kind'], 'title': blk['title'],
                'blocks': [fa_finish_block(b) for b in blk['blocks']]}
    return {'t': 'p', 'segs': []}


def fa_parse_inner(html: str) -> list:
    """admonition / details 内层 html → 设备端块序列（失败回退空列表）。"""
    try:
        p = FaBlockParser()
        p.feed(html)
        p.close()
        p._flush_inline()
        return [fa_finish_block(b) for b in p.blocks]
    except Exception:
        return []


def fa_finish_segs(segs: list) -> list:
    """相邻同键 segment 合并（减小体积）；保持顺序。"""
    out = []
    for s in segs:
        if out and out[-1]['k'] == s['k'] and out[-1].get('href') == s.get('href'):
            out[-1]['v'] += s['v']
        else:
            out.append({'k': s['k'], 'v': s['v'], **({'href': s['href']} if s.get('href') else {})})
    return out


def fa_transform_block(b: dict):
    """源 block → 设备端块；返回 None 表示跳过（html 截图容器）。"""
    t = b.get('type')
    if t == 'heading':
        level = b.get('level') if isinstance(b.get('level'), int) else 2
        return {'t': 'h', 'level': level, 'text': fa_str(b.get('text'))}
    if t == 'paragraph':
        segs = fa_inline_segs(fa_str(b.get('html')), fa_str(b.get('text')))
        return {'t': 'p', 'segs': fa_finish_segs(segs)}
    if t == 'code':
        return {'t': 'code', 'lang': fa_str(b.get('language')), 'text': fa_str(b.get('text'))}
    if t == 'admonition':
        kind = fa_str(b.get('kind'))
        title = fa_str(b.get('title'))
        blocks = fa_parse_inner(fa_str(b.get('html')))
        if len(blocks) == 1 and blocks[0]['t'] == 'note':
            # 源 html 自带 <div class="admonition …"> 包裹：解包，避免双层嵌套
            inner = blocks[0]
            blocks = inner.get('blocks') or []
            kind = kind or fa_str(inner.get('kind'))
            title = title or fa_str(inner.get('title'))
        return {'t': 'note', 'kind': kind, 'title': title, 'blocks': blocks}
    if t == 'details':
        summary = fa_str(b.get('summary'))
        blocks = fa_parse_inner(fa_str(b.get('html')))
        if len(blocks) == 1 and blocks[0]['t'] == 'det':
            # 源 html 自带 <details> 包裹：解包
            inner = blocks[0]
            blocks = inner.get('blocks') or []
            summary = summary or fa_str(inner.get('summary'))
        return {'t': 'det', 'summary': summary, 'blocks': blocks}
    if t == 'list':
        items = []
        for it in (b.get('items') or []):
            if isinstance(it, dict):
                items.append(fa_finish_segs(
                    fa_inline_segs(fa_str(it.get('html')), fa_str(it.get('text')))))
        return {'t': 'list', 'ordered': 1 if b.get('ordered') is True else 0, 'items': items}
    if t == 'table':
        headers = [fa_str(h) for h in (b.get('headers') or [])]
        rows = [[fa_str(c) for c in (r if isinstance(r, list) else [])]
                for r in (b.get('rows') or []) if isinstance(r, list)]
        return {'t': 'table', 'headers': headers, 'rows': rows}
    if t == 'quote':
        segs = fa_inline_segs(fa_str(b.get('html')), fa_str(b.get('text')))
        return {'t': 'q', 'segs': fa_finish_segs(segs)}
    if t == 'hr':
        return {'t': 'hr'}
    return None  # html 截图容器：跳过


def fa_sanitize_block(blk: dict):
    """递归校验/规整设备端块：空段落剔除、嵌套块递归、列表项空段剔除。"""
    t = blk.get('t')
    if t in ('p', 'q'):
        segs = [s for s in (blk.get('segs') or [])
                if isinstance(s, dict) and isinstance(s.get('v'), str) and s['v'].strip() != '']
        if segs:
            if segs[0]['k'] == 't':
                segs[0]['v'] = segs[0]['v'].lstrip()
                if segs[0]['v'] == '':
                    del segs[0]
        if segs:
            if segs[-1]['k'] == 't':
                segs[-1]['v'] = segs[-1]['v'].rstrip()
                if segs[-1]['v'] == '':
                    segs.pop()
        blk['segs'] = segs
        return len(segs) > 0
    if t == 'h':
        return blk.get('text') != ''
    if t == 'code':
        return blk.get('text') != ''
    if t in ('note', 'det'):
        blocks = [b for b in (blk.get('blocks') or [])
                  if isinstance(b, dict) and fa_sanitize_block(b)]
        blk['blocks'] = blocks
        if t == 'note':
            return len(blocks) > 0 or blk.get('title') != ''
        return blk.get('summary') != '' or len(blocks) > 0
    if t == 'list':
        items = [segs for segs in (blk.get('items') or [])
                 if segs and fa_segs_text(segs).strip() != '']
        blk['items'] = items
        return len(items) > 0
    if t == 'table':
        return len(blk.get('headers') or []) > 0 or len(blk.get('rows') or []) > 0
    if t == 'hr':
        return True
    return False


def insert_fastapi(conn: sqlite3.Connection, path: str):
    """第 4 源：FastAPI 官方文档。fastapi_pages（列表/搜索）+ fastapi_page_body
    （预变换块序列）。图片/截图跳过（离线应用不加载外链）。"""
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    pages = data.get('pages') if isinstance(data, dict) else None
    if not isinstance(pages, list):
        print(f'警告：{path} 缺少 pages 数组', file=sys.stderr)
        return 0, 0, 0

    page_rows = []
    body_rows = []
    seen = set()
    for sort_order, page in enumerate(pages):
        if not isinstance(page, dict):
            continue
        page_id = fa_str(page.get('id'))
        if page_id == '' or page_id in seen:
            continue
        seen.add(page_id)
        title = fa_str(page.get('title'))
        section = fa_str(page.get('section'))
        path_titles = [fa_str(x) for x in (page.get('path') or []) if isinstance(x, str)]
        description = fa_str(page.get('description'))
        content_text = fa_str(page.get('content_text'))
        blocks = []
        for b in (page.get('blocks') or []):
            if not isinstance(b, dict):
                continue
            try:
                dev = fa_transform_block(b)
            except Exception:
                dev = None
            if dev is not None and fa_sanitize_block(dev):
                blocks.append(dev)
        depth = max(0, len(path_titles) - 2)
        path_proj = ' / '.join(path_titles)
        content_proj = ' '.join(
            x for x in (page_id, title, section, path_proj, description, content_text) if x)
        page_rows.append((
            page_id,
            section,
            title,
            fa_str(page.get('url')),
            compact(path_titles),
            description,
            content_text,
            depth,
            sort_order,
            len(blocks),
            fnv1a(compact({k: page.get(k) for k in
                           ('id', 'title', 'url', 'section', 'path', 'description',
                            'content_text', 'blocks')})),
            *search_cols_for(title, description, content_proj),
        ))
        body_rows.append((page_id, compact({'blocks': blocks})))

    conn.executemany(
        'INSERT OR REPLACE INTO fastapi_pages (id, section, title, url, path_json, '
        'description, content_text, depth, sort_order, block_count, content_hash, '
        'seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        page_rows)
    conn.executemany(
        'INSERT OR REPLACE INTO fastapi_page_body (page_id, body) VALUES (?,?)',
        body_rows)
    return len(page_rows), sum(len(r[1]) for r in body_rows), len(seen)


# 相对链接补全：spring blocks 的 html 里约 450 个相对 href（如 "index.html"、
# "tutorial/first-application/index.html#anchor"），用该页 url 作 base 绝对化，
# 设备端 resolveLink 才能解析出文档 id
_HREF_RE = re.compile(r'href="([^"]*)"')


def sp_absolutize_html(html: str, page_url: str) -> str:
    if not html:
        return html

    def repl(m):
        v = m.group(1)
        if v.startswith(('http://', 'https://', '#', 'mailto:')):
            return m.group(0)
        return 'href="' + urljoin(page_url, v) + '"'

    return _HREF_RE.sub(repl, html)


def insert_spring(conn: sqlite3.Connection, path: str, lang: str):
    """第 5 源：Spring Boot 官方文档。spring_pages / spring_page_body /
    spring_property（应用属性大表拆分）。
    与 insert_fastapi 同构，差异：
    - 相对链接构建期用页 url 绝对化（源数据未清洗）；
    - section_key 双语归一（zh/en 分区名不同，跨语言对齐靠 key）；
    - error 兜底页（Javadoc 原始页）标记 has_error，前端弱化展示；
    - 应用属性页的「名称/描述/默认值」大表逐行拆入 spring_property。"""
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    pages = data.get('pages') if isinstance(data, dict) else None
    if not isinstance(pages, list):
        print(f'警告：{path} 缺少 pages 数组', file=sys.stderr)
        return 0, 0, 0, 0
    meta = data.get('meta') if isinstance(data, dict) else {}
    version_note = fa_str(meta.get('version_note')) if isinstance(meta, dict) else ''
    section_keys = SPRING_SECTION_KEYS.get(lang, {})

    page_rows = []
    body_rows = []
    prop_rows = []
    seen = set()
    prop_seq = 0
    for sort_order, page in enumerate(pages):
        if not isinstance(page, dict):
            continue
        page_id = fa_str(page.get('id'))
        if page_id == '' or page_id in seen:
            continue
        seen.add(page_id)
        title = fa_str(page.get('title'))
        section = fa_str(page.get('section'))
        section_key = section_keys.get(section, section)
        page_url = fa_str(page.get('url'))
        path_titles = [fa_str(x) for x in (page.get('path') or []) if isinstance(x, str)]
        description = fa_str(page.get('description'))
        content_text = fa_str(page.get('content_text'))
        has_error = 1 if fa_str(page.get('error')) != '' else 0
        blocks = []
        last_heading = ''
        for b in (page.get('blocks') or []):
            if not isinstance(b, dict):
                continue
            # 相对链接补全（源数据段落/列表/提示块 html 未绝对化）
            b_type = b.get('type')
            if b_type in ('paragraph', 'admonition'):
                b = dict(b)
                b['html'] = sp_absolutize_html(fa_str(b.get('html')), page_url)
            elif b_type == 'list':
                items = []
                for it in (b.get('items') or []):
                    if isinstance(it, dict):
                        it = dict(it)
                        it['html'] = sp_absolutize_html(fa_str(it.get('html')), page_url)
                    items.append(it)
                b = dict(b)
                b['items'] = items
            # 应用属性页：名称/描述/默认值 三列表逐行拆入 spring_property（category 取前置标题）
            if (page_id == SPRING_PROP_PAGE_ID and b_type == 'table'
                    and len(b.get('headers') or []) == 3):
                for row in (b.get('rows') or []):
                    if not isinstance(row, list) or len(row) < 1:
                        continue
                    cells = [fa_str(c) for c in row]
                    if cells[0] == '':
                        continue
                    while len(cells) < 3:
                        cells.append('')
                    prop_rows.append((cells[0], cells[1], cells[2], last_heading, prop_seq))
                    prop_seq += 1
            if b_type == 'heading':
                last_heading = fa_str(b.get('text'))
            try:
                dev = fa_transform_block(b)
            except Exception:
                dev = None
            if dev is not None and fa_sanitize_block(dev):
                blocks.append(dev)
        depth = max(0, len(path_titles) - 2)
        path_proj = ' / '.join(path_titles)
        content_proj = ' '.join(
            x for x in (page_id, title, section, path_proj, description, content_text) if x)
        page_rows.append((
            page_id,
            section,
            section_key,
            title,
            page_url,
            compact(path_titles),
            description,
            content_text,
            depth,
            sort_order,
            len(blocks),
            has_error,
            fnv1a(compact({k: page.get(k) for k in
                           ('id', 'title', 'url', 'section', 'path', 'description',
                            'content_text', 'blocks', 'error')})),
            *search_cols_for(title, description, content_proj),
        ))
        body_rows.append((page_id, compact({'blocks': blocks})))

    conn.executemany(
        'INSERT OR REPLACE INTO spring_pages (id, section, section_key, title, url, path_json, '
        'description, content_text, depth, sort_order, block_count, has_error, content_hash, '
        'seg_title, seg_summary, seg_content, py_full, py_init) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        page_rows)
    conn.executemany(
        'INSERT OR REPLACE INTO spring_page_body (page_id, body) VALUES (?,?)',
        body_rows)
    if prop_rows:
        conn.executemany(
            'INSERT OR REPLACE INTO spring_property (name, description, default_value, '
            'category, sort_order) VALUES (?,?,?,?,?)',
            prop_rows)
    if version_note != '':
        conn.execute(
            "INSERT OR REPLACE INTO meta (key, value) VALUES ('spring_version', ?)",
            (version_note,))
    return len(page_rows), sum(len(r[1]) for r in body_rows), len(prop_rows), len(seen)


def install_db(temp_path: str, db_path: str):
    """temp → 正式路径。目标被 DevEco 等进程锁定（拒绝删除但允许共享写）时，
    退化为共享句柄流式覆写（与 JSON 截断同一类合法途径）。"""
    try:
        os.replace(temp_path, db_path)
        return
    except PermissionError:
        pass
    with open(temp_path, 'rb') as src, open(db_path, 'r+b') as dst:
        while True:
            chunk = src.read(1 << 20)
            if not chunk:
                break
            dst.write(chunk)
        dst.truncate()
    os.remove(temp_path)


def build_lang(lang: str) -> str:
    db_path = os.path.join(RAWFILE_DIR, DB_FILES[lang])
    temp_path = db_path + '.tmp'
    if os.path.exists(temp_path):
        os.remove(temp_path)
    conn = sqlite3.connect(temp_path)
    try:
        conn.execute('PRAGMA journal_mode = DELETE')
        conn.execute(COMMANDS_SCHEMA)
        conn.execute(LANGUAGES_SCHEMA)
        conn.execute(OHOS_DOCS_SCHEMA)
        conn.execute(OHOS_BODY_SCHEMA)
        conn.execute(OHOS_APIS_SCHEMA)
        conn.execute(FASTAPI_PAGES_SCHEMA)
        conn.execute(FASTAPI_BODY_SCHEMA)
        conn.execute(SPRING_PAGES_SCHEMA)
        conn.execute(SPRING_BODY_SCHEMA)
        conn.execute(SPRING_PROPERTY_SCHEMA)
        conn.execute('CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_commands_category ON commands(category)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_commands_category_l2 ON commands(category, category_l2)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_languages_rank ON languages(rank)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_languages_tag ON languages(primary_tag)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_ohos_docs_kit ON ohos_docs(kit)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_ohos_docs_subsystem ON ohos_docs(subsystem)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_ohos_apis_doc ON ohos_apis(doc_id)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_fastapi_section_sort ON fastapi_pages(section, sort_order)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_spring_section_sort ON spring_pages(section_key, sort_order)')
        conn.execute('CREATE INDEX IF NOT EXISTS idx_spring_prop_name ON spring_property(name)')

        cmd_count = insert_commands(conn, os.path.join(DATA_DIR, CMD_JSON[lang]))
        pldb_count = insert_languages(conn, os.path.join(DATA_DIR, PLDB_JSON[lang]))
        ohos_path = os.path.join(DATA_DIR, OHOS_JSON[lang])
        ohos_count, ohos_body_bytes, ohos_api_count = 0, 0, 0
        if os.path.exists(ohos_path):
            ohos_count, ohos_body_bytes, ohos_api_count = insert_ohos(conn, ohos_path)
        else:
            print(f'[{lang}] 跳过 OpenHarmony 数据（缺少 {OHOS_JSON[lang]}）', file=sys.stderr)

        fa_path = os.path.join(DATA_DIR, FASTAPI_JSON[lang])
        fa_count, fa_body_bytes = 0, 0
        if os.path.exists(fa_path):
            fa_count, fa_body_bytes, _fa_seen = insert_fastapi(conn, fa_path)
        else:
            print(f'[{lang}] 跳过 FastAPI 数据（缺少 {FASTAPI_JSON[lang]}）', file=sys.stderr)

        sp_path = os.path.join(DATA_DIR, SPRING_JSON[lang])
        sp_count, sp_body_bytes, sp_prop_count = 0, 0, 0
        if os.path.exists(sp_path):
            sp_count, sp_body_bytes, sp_prop_count, _sp_seen = insert_spring(conn, sp_path, lang)
        else:
            print(f'[{lang}] 跳过 Spring 数据（缺少 {SPRING_JSON[lang]}）', file=sys.stderr)

        conn.execute(SEARCH_DOC_VIEW)
        conn.execute(FTS_SEARCH)
        conn.execute(
            "INSERT INTO fts_search (doc_id, source, title, summary, content, seg_title, seg_summary, "
            "seg_content, py_full, py_init, group1, group2, group3) "
            "SELECT doc_id, source, title, summary, content, seg_title, seg_summary, seg_content, "
            "py_full, py_init, group1, group2, group3 FROM search_doc")
        conn.execute(
            "INSERT OR REPLACE INTO meta (key, value) VALUES ('seed_schema', '6')")
        conn.commit()
        conn.execute('VACUUM')
        conn.commit()

        # 构建期自检
        fts_hits = conn.execute(
            "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH 'ls*'").fetchone()[0]
        doc_total = conn.execute('SELECT COUNT(*) FROM search_doc').fetchone()[0]
        seg_hits = conn.execute(
            "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ?",
            ('{seg_title seg_summary seg_content} : "文件"*',)).fetchone()[0]
        py_hits = conn.execute(
            "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ?",
            ('{py_full py_init} : "wenjian"*',)).fetchone()[0]
        ohos_api_hits = 0
        ohos_api_row_hits = 0
        if ohos_count > 0:
            ohos_api_hits = conn.execute(
                "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ?",
                ('{seg_title seg_summary seg_content} : "dupfiledescriptor"*',)).fetchone()[0]
            ohos_api_row_hits = conn.execute(
                "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ? AND source = 'ohos_api'",
                ('{seg_title seg_summary seg_content} : "dupfiledescriptor"*',)).fetchone()[0]
        fa_doc_total = 0
        fa_fts_hits = 0
        if fa_count > 0:
            fa_doc_total = conn.execute(
                "SELECT COUNT(*) FROM search_doc WHERE source = 'fastapi'").fetchone()[0]
            fa_fts_hits = conn.execute(
                "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ? AND source = 'fastapi'",
                ('{seg_title seg_summary seg_content} : "async"*',)).fetchone()[0]
        fa_sample = conn.execute(
            "SELECT doc_id, source, title FROM fts_search WHERE fts_search MATCH ? "
            "AND source = 'fastapi' LIMIT 3",
            ('{seg_title seg_summary seg_content} : "async"*',)).fetchall()
        sp_doc_total = 0
        sp_fts_hits = 0
        sp_prop_total = sp_prop_count
        if sp_count > 0:
            sp_doc_total = conn.execute(
                "SELECT COUNT(*) FROM search_doc WHERE source = 'spring'").fetchone()[0]
            sp_fts_hits = conn.execute(
                "SELECT COUNT(*) FROM fts_search WHERE fts_search MATCH ? AND source = 'spring'",
                ('{seg_title seg_summary seg_content} : "datasource"*',)).fetchone()[0]
            sp_prop_total = conn.execute('SELECT COUNT(*) FROM spring_property').fetchone()[0]
        sp_sample = conn.execute(
            "SELECT doc_id, source, title FROM fts_search WHERE fts_search MATCH ? "
            "AND source = 'spring' LIMIT 3",
            ('{seg_title seg_summary seg_content} : "datasource"*',)).fetchall()
        sample = conn.execute(
            "SELECT doc_id, source, title FROM fts_search WHERE fts_search MATCH ? LIMIT 3",
            ('"grep"*',)).fetchall()
    finally:
        conn.close()

    install_db(temp_path, db_path)

    size_mb = os.path.getsize(db_path) / 1024 / 1024
    print(f'[{lang}] commands={cmd_count} languages={pldb_count} ohos_docs={ohos_count} '
          f'ohos_apis={ohos_api_count} ohos_body={ohos_body_bytes / 1024 / 1024:.1f}MB '
          f'fastapi_pages={fa_count} fastapi_body={fa_body_bytes / 1024 / 1024:.1f}MB '
          f'fa_search_doc={fa_doc_total} fa_fts("async")={fa_fts_hits} '
          f'spring_pages={sp_count} spring_body={sp_body_bytes / 1024 / 1024:.1f}MB '
          f'spring_props={sp_prop_total} sp_search_doc={sp_doc_total} sp_fts("datasource")={sp_fts_hits} '
          f'search_doc={doc_total} '
          f'fts("ls*")={fts_hits} seg("文件")={seg_hits} py("wenjian")={py_hits} '
          f'ohos("dupfiledescriptor")={ohos_api_hits} ohos_api_rows={ohos_api_row_hits} '
          f'size={size_mb:.1f}MB')
    for row in sample:
        print(f'    sample: {row}')
    for row in fa_sample:
        print(f'    fastapi sample: {row}')
    for row in sp_sample:
        print(f'    spring sample: {row}')
    with open(db_path, 'rb') as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    return digest


def package_zip():
    """把两个库压成 rawfile/termpedia_db.zip（DEFLATE-9、固定时间戳保证字节确定性），
    并删除 rawfile 里的裸 .db——rawfile 在 HAP 内是零压缩存储，不带 zip 的话
    安装包会直接背上 620MB。只做打包、不重建库，可独立调用。"""
    zip_path = os.path.join(RAWFILE_DIR, SEED_ZIP)
    tmp_path = zip_path + '.tmp'
    if os.path.exists(tmp_path):
        os.remove(tmp_path)
    with zipfile.ZipFile(tmp_path, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for lang in ('en', 'zh'):
            name = DB_FILES[lang]
            src = os.path.join(RAWFILE_DIR, name)
            if not os.path.exists(src) or os.path.getsize(src) == 0:
                raise FileNotFoundError(f'缺少待打包文件: {src}')
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o600 << 16
            with open(src, 'rb') as f, zf.open(info, 'w') as dst:
                while True:
                    chunk = f.read(1 << 20)
                    if not chunk:
                        break
                    dst.write(chunk)
    os.replace(tmp_path, zip_path)
    for lang in ('en', 'zh'):
        raw_db = os.path.join(RAWFILE_DIR, DB_FILES[lang])
        if os.path.exists(raw_db):
            try:
                os.remove(raw_db)
            except PermissionError:
                # DevEco 等进程锁定（拒绝删除但允许共享写）：截断为 0 字节，
                # 不随包产生体积；下次构建 build_lang 会先重写完整库再打包
                with open(raw_db, 'r+b') as f:
                    f.truncate(0)
                print(f'警告：{raw_db} 被占用，已截断为 0 字节（下次构建前请关闭占用进程以便删除）',
                      file=sys.stderr)
    size_mb = os.path.getsize(zip_path) / 1024 / 1024
    print(f'seed zip: {SEED_ZIP} size={size_mb:.1f}MB')
    return zip_path


def sha256_of(path: str) -> str:
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def write_seed_meta(zip_digest: str, db_digests: dict):
    """设备端指纹：seed_meta.txt 整体内容作为 marker 比对，变化即整库重装。
    保留逐库 sha256 行，为后续增量更新对账预留。"""
    meta_path = os.path.join(RAWFILE_DIR, 'seed_meta.txt')
    with open(meta_path, 'w', encoding='utf-8') as f:
        f.write(f'{SEED_ZIP} {zip_digest}\n')
        for lang in ('en', 'zh'):
            f.write(f"{DB_FILES[lang]} {db_digests[lang]}\n")
    print(f'seed_meta.txt written: {meta_path}')


def main():
    os.makedirs(RAWFILE_DIR, exist_ok=True)
    missing = [f for f in list(CMD_JSON.values()) + list(PLDB_JSON.values()) + list(OHOS_JSON.values())
               + list(FASTAPI_JSON.values()) + list(SPRING_JSON.values())
               if not os.path.exists(os.path.join(DATA_DIR, f))]
    if missing:
        print(f'缺少输入文件: {missing}（应位于 tools/data/）', file=sys.stderr)
        sys.exit(1)
    digests = {}
    for lang in ('en', 'zh'):
        digests[lang] = build_lang(lang)

    # 打包：两库 → rawfile/termpedia_db.zip，删除裸 .db
    zip_path = package_zip()
    zip_digest = sha256_of(zip_path)

    # 设备端指纹：内容变化 → sha 变化 → 首启整库重装
    write_seed_meta(zip_digest, digests)


if __name__ == '__main__':
    main()
