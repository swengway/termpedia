/**
 * Spring Boot 官方文档数据模型（第 5 源）。
 *
 * 列表用 SpringPageSummary（spring_pages 表投影）；
 * 正文复用 Fastapi 正文模型（构建期同一套 fa_transform_block 生成，
 * 见 model/Fastapi.ets 的 FastapiBody/FastapiBlock/FastapiSeg）。
 * 中英文为两份独立数据（id 跨语言关联 99.3%），另有 2 页仅英文
 * （enOnly=true，zh 模式列表合并展示并标角标）。
 */

// 分区（spring_pages.section_key 聚合，双语归一键）：入门 / 教程 / 参考文档等 9 个
export interface SpringSection {
  key: string;
  label: string;
  pageCount: number;
}

// 文档页摘要（列表/搜索用）
export interface SpringPageSummary {
  id: string;             // appendix/application-properties/index
  section: string;        // 附录 / Appendix（当前语言分区名）
  sectionKey: string;     // appendix（跨语言归一键）
  title: string;
  url: string;            // https://docs.spring.io/spring-boot/4.2.0/appendix/....html
  pathTitles: string[];   // 目录路径面包屑
  description: string;
  depth: number;          // 目录缩进层级
  sortOrder: number;
  blockCount: number;
  hasError: boolean;      // Javadoc 兜底页（原始页抓取失败），弱化展示
  enOnly: boolean;        // 仅英文库有（zh 模式合并展示时标记）
}

export function emptySpringPageSummary(): SpringPageSummary {
  return {
    id: '',
    section: '',
    sectionKey: '',
    title: '',
    url: '',
    pathTitles: [],
    description: '',
    depth: 0,
    sortOrder: 0,
    blockCount: 0,
    hasError: false,
    enOnly: false
  };
}

// 应用属性（spring_property 表投影，属性速查页用）
export interface SpringProperty {
  name: string;           // spring.datasource.url
  description: string;
  defaultValue: string;   // 可能为空串
  category: string;       // 数据属性 / Data Properties
}

export function emptySpringProperty(): SpringProperty {
  return {
    name: '',
    description: '',
    defaultValue: '',
    category: ''
  };
}

// 属性分类（GROUP BY category，速查页默认视图）
export interface SpringPropCategory {
  category: string;
  itemCount: number;
}
