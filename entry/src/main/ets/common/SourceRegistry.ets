/**
 * 数据源注册表 —— "搜索是壳、数据是芯"的设备端侧写。
 *
 * 新数据源接入步骤（约定）：
 * 1. tools/build_db.py：物理表 + search_doc 视图追加一段 UNION ALL（带 source 标识）；
 * 2. 本表追加一条 SourceMeta（展示名 + 分组顺序）；
 * 3. SearchPage 按本表动态分组渲染，未知 source 走通用卡片占位。
 * 搜索 SQL 与 Repository 逻辑零改动。
 */

export interface SourceMeta {
  source: string;
  labelZh: string;
  labelEn: string;
}

export const SOURCE_REGISTRY: SourceMeta[] = [
  { source: 'cmd', labelZh: 'Linux 命令', labelEn: 'Linux Commands' },
  { source: 'pldb', labelZh: '百科', labelEn: 'Encyclopedia' },
  { source: 'ohos', labelZh: 'OpenHarmony 文档', labelEn: 'OpenHarmony Docs' },
  { source: 'ohos_api', labelZh: 'OpenHarmony 接口', labelEn: 'OpenHarmony APIs' },
  { source: 'fastapi', labelZh: 'FastAPI 文档', labelEn: 'FastAPI Docs' },
  { source: 'spring', labelZh: 'Spring Boot 文档', labelEn: 'Spring Boot Docs' }
];
