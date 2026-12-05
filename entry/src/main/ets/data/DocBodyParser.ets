import {
  FastapiBody, FastapiBlock, FastapiSeg,
  emptyFastapiBody, emptyFastapiBlock, emptyFastapiSeg
} from '../model/Fastapi';

/**
 * 文档正文 JSON 统一解析（FastAPI / Spring Boot 共用）。
 *
 * body 由构建期 tools/build_db.py 的 fa_transform_block/fa_sanitize_block
 * 生成（紧凑键名 t/segs/lang/…），设备端 JSON.parse 后逐字段类型兜底，
 * 递归规整嵌套 blocks，损坏时返回空结构按无正文渲染。
 */

// JSON.parse 一次性转为命名模型；逐字段类型兜底，递归规整嵌套 blocks
export function parseDocBody(body: string): FastapiBody {
  const result: FastapiBody = emptyFastapiBody();
  try {
    const parsed = JSON.parse(body) as FastapiBody;
    if (Array.isArray(parsed.blocks)) {
      for (const raw of parsed.blocks) {
        result.blocks.push(normalizeDocBlock(raw));
      }
    }
  } catch (err) {
    // 正文损坏时返回空结构，页面按无正文渲染
  }
  return result;
}

function normalizeDocBlock(raw: FastapiBlock): FastapiBlock {
  const blk: FastapiBlock = emptyFastapiBlock();
  if (raw === null || raw === undefined) {
    return blk;
  }
  blk.t = typeof raw.t === 'string' ? raw.t : 'p';
  blk.level = typeof raw.level === 'number' ? raw.level : 0;
  blk.text = typeof raw.text === 'string' ? raw.text : '';
  blk.lang = typeof raw.lang === 'string' ? raw.lang : '';
  blk.ordered = typeof raw.ordered === 'number' ? raw.ordered : 0;
  blk.summary = typeof raw.summary === 'string' ? raw.summary : '';
  blk.kind = typeof raw.kind === 'string' ? raw.kind : '';
  blk.title = typeof raw.title === 'string' ? raw.title : '';
  if (Array.isArray(raw.segs)) {
    for (const s of raw.segs) {
      blk.segs.push(normalizeDocSeg(s));
    }
  }
  if (Array.isArray(raw.items)) {
    for (const item of raw.items) {
      if (Array.isArray(item)) {
        const segs: FastapiSeg[] = [];
        for (const s of item) {
          segs.push(normalizeDocSeg(s));
        }
        blk.items.push(segs);
      }
    }
  }
  if (Array.isArray(raw.headers)) {
    for (const h of raw.headers) {
      blk.headers.push(typeof h === 'string' ? h : '');
    }
  }
  if (Array.isArray(raw.rows)) {
    for (const row of raw.rows) {
      if (Array.isArray(row)) {
        const cells: string[] = [];
        for (const cell of row) {
          cells.push(typeof cell === 'string' ? cell : '');
        }
        blk.rows.push(cells);
      }
    }
  }
  if (Array.isArray(raw.blocks)) {
    for (const child of raw.blocks) {
      blk.blocks.push(normalizeDocBlock(child));
    }
  }
  return blk;
}

function normalizeDocSeg(raw: FastapiSeg): FastapiSeg {
  const seg: FastapiSeg = emptyFastapiSeg();
  if (raw === null || raw === undefined) {
    return seg;
  }
  seg.k = typeof raw.k === 'string' ? raw.k : 't';
  seg.v = typeof raw.v === 'string' ? raw.v : '';
  seg.href = typeof raw.href === 'string' ? raw.href : '';
  return seg;
}
