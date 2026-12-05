#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v2 检索栈验证：bigram 召回 / 拼音 / 多词 AND / bm25 排序 / 与 LIKE 对比。
查询侧与 App 端一致：先 seg_tokenize（bigram 化）再拼 FTS 表达式。"""
import io
import os
import sys
import zipfile

import sqlite3

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_db import seg_tokenize

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')

# rawfile 只带 zip：首次验证时解包到 tools/build/ 缓存
ZIP = 'entry/src/main/resources/rawfile/termpedia_db.zip'
BUILD_DIR = 'tools/build'
DB = os.path.join(BUILD_DIR, 'termpedia_zh.db')
if not os.path.exists(DB) or os.path.getsize(DB) == 0:
    os.makedirs(BUILD_DIR, exist_ok=True)
    with zipfile.ZipFile(ZIP) as zf:
        zf.extract('termpedia_zh.db', BUILD_DIR)
    print(f'extracted {DB} from {ZIP}')
conn = sqlite3.connect(DB)

BM25 = ('bm25(fts_search, 0.0, 0.0, 12.0, 4.0, 0.0, 12.0, 4.0, 1.0, 3.0, 3.0, 0.0, 0.0, 0.0)')


def seg_expr(kw):
    """与 App 端 SearchRepository.buildSegMatch 一致：tokenize → 每 token 列过滤前缀 → AND。"""
    tokens = seg_tokenize(kw).split()
    return ' '.join('{seg_title seg_summary seg_content} : "%s"*' % t for t in tokens)



def fts(expr, limit=8):
    return conn.execute(
        'SELECT doc_id, source, title, substr(summary,1,30) FROM fts_search '
        f'WHERE fts_search MATCH ?1 ORDER BY {BM25} LIMIT ?2', (expr, limit)).fetchall()


def like(kw, limit=8):
    return conn.execute(
        'SELECT doc_id, source, title FROM search_doc WHERE title LIKE ?1 OR summary LIKE ?1 '
        'OR content LIKE ?1 LIMIT ?2', (f'%{kw}%', limit)).fetchall()


print('== 1. 中文子串 bigram 召回（对比 LIKE）==')
for kw in ('文件', '磁盘阵列', '显示文件', '正则表达式'):
    fts_hits = fts(seg_expr(kw), 200)
    like_hits = like(kw, 200)
    print(f'kw={kw!r:14} fts={len(fts_hits):4d} like={len(like_hits):4d}  top3={[(r[2], r[1]) for r in fts_hits[:3]]}')

print()
print('== 2. 拼音检索 ==')
for kw in ('wenjian', 'cipan', 'bash'):
    expr = '{py_full py_init} : "%s"*' % kw
    hits = fts(expr, 5)
    print(f'py={kw!r:10} hits={len(hits)}  top3={[(r[2]) for r in hits[:3]]}')

print()
print('== 3. 英文前缀（原文列 + seg 列双路）==')
for kw in ('grep', 'disk'):
    expr = '"%s"*' % kw
    hits = fts(expr, 5)
    print(f'en={kw!r:10} hits={len(hits)}  top3={[(r[2], r[1]) for r in hits[:3]]}')

print()
print('== 4. 多词 AND ==')
expr = '{seg_title seg_summary seg_content} : "删除"* {seg_title seg_summary seg_content} : "文件"*'
hits = fts(expr, 5)
print(f'"删除" AND "文件" hits={len(hits)}  top3={[(r[2]) for r in hits[:3]]}')

print()
print('== 5. bm25 排序合理性（标题命中应靠前）==')
hits = fts('{seg_title seg_summary seg_content} : "文件"*', 10)
print('top10:', [(r[2][:18], r[1]) for r in hits])

print()
print('== 6. 命令描述词检索（v2 扩投影后新能力）==')
for kw in ('复制文件', '创建目录'):
    hits = fts(seg_expr(kw), 5)
    print(f'kw={kw!r:10} hits={len(hits)}  top3={[(r[2]) for r in hits[:3]]}')

print()
print('== 7. OpenHarmony 第 3 源（v3）==')
ohos_doc_total = conn.execute("SELECT COUNT(*) FROM ohos_docs").fetchone()[0]
ohos_body_total = conn.execute("SELECT COUNT(*) FROM ohos_doc_body").fetchone()[0]
kits = conn.execute(
    'SELECT kit, kit_display, COUNT(*) FROM ohos_docs GROUP BY kit ORDER BY COUNT(*) DESC LIMIT 3').fetchall()
print(f'ohos_docs={ohos_doc_total} ohos_doc_body={ohos_body_total} kits_top={kits}')
for kw in ('进程间通信', '蓝牙', 'dupFileDescriptor', 'rknn'):
    hits = fts(seg_expr(kw), 5)
    print(f'kw={kw!r:20} hits={len(hits)}  top3={[(r[2][:26], r[1]) for r in hits[:3]]}')
rpc_body = conn.execute(
    "SELECT length(body) FROM ohos_doc_body WHERE doc_id='apis-ipc-kit/js-apis-rpc'").fetchone()
print(f'rpc body length={rpc_body[0] if rpc_body else None}')
rpc_apis = conn.execute(
    "SELECT api_count, section_count FROM ohos_docs WHERE id='apis-ipc-kit/js-apis-rpc'").fetchone()
print(f'rpc api_count={rpc_apis[0]} section_count={rpc_apis[1]}')

print()
print('== 8. OpenHarmony 方法级/正文级检索（v4）==')
api_total = conn.execute("SELECT COUNT(*) FROM ohos_apis").fetchone()[0]
print(f'ohos_apis={api_total}')
# 方法名应命中 ohos_api 行（标题级），且 doc_id 形如 docId#name 可拆出跳转锚点
for kw in ('dupFileDescriptor', 'CheckSelfPermission', 'getBundleName', 'requestPermissionsFromUser'):
    hits = fts(seg_expr(kw), 6)
    print(f'kw={kw!r:30} hits={len(hits)}  top3={[(r[0][:44], r[1]) for r in hits[:3]]}')
# 正文/表格级关键词应命中文档行（v4 前为 0）
for kw in ('生命周期', '错误码', '权限'):
    hits = fts(seg_expr(kw), 6)
    print(f'kw={kw!r:30} hits={len(hits)}  top3={[(r[2][:26], r[1]) for r in hits[:3]]}')
# 方法行必须都指向存在的文档（跳转完整性）
orphans = conn.execute(
    "SELECT COUNT(*) FROM ohos_apis a LEFT JOIN ohos_docs d ON a.doc_id = d.id "
    "WHERE d.id IS NULL").fetchone()[0]
print(f'ohos_apis orphan doc refs={orphans} (must be 0)')
# 抽查一个方法行的锚点拆分
sample_api = conn.execute(
    "SELECT id, doc_id, full_name FROM ohos_apis WHERE name='dupFileDescriptor' LIMIT 1").fetchone()
if sample_api:
    anchor_ok = sample_api[0] == sample_api[1] + '#' + sample_api[2].split('.')[-1]
    print(f'api row sample: id={sample_api[0]} full_name={sample_api[2]} anchor_ok={anchor_ok}')

conn.close()
print()
print('ALL DONE')
