import { Lang } from './Theme';

// 一级分类：key 与库中 category 列的取值一致（英文原文，语言无关）
export interface CategoryInfo {
  key: string;
  nameZh: string;
  nameEn: string;
  count: number;
  iconText: string;
}

// 二级分类：key 与库中 category_l2 列的取值一致
export interface SubcategoryInfo {
  key: string;
  nameZh: string;
  nameEn: string;
  count: number;
}

// 未归档命令的固定标识（数据里 673 条无二级分类）
export const CATEGORY_OTHER_KEY: string = 'Uncategorized';

// 一级分类元数据，顺序对应数据里 category_l3 编码的 1~12 + 其他
export const CATEGORY_L1_META: CategoryInfo[] = [
  { key: 'File & Directory Management', nameZh: '文件与目录管理', nameEn: 'File & Directory Management', count: 0, iconText: '文' },
  { key: 'Text & Data Processing', nameZh: '文本与数据处理', nameEn: 'Text & Data Processing', count: 0, iconText: '本' },
  { key: 'Compression, Archiving & Backup', nameZh: '压缩与备份', nameEn: 'Compression, Archiving & Backup', count: 0, iconText: '压' },
  { key: 'Processes, Services & Scheduling', nameZh: '进程与调度', nameEn: 'Processes, Services & Scheduling', count: 0, iconText: '进' },
  { key: 'Users, Permissions & Security', nameZh: '用户与安全', nameEn: 'Users, Permissions & Security', count: 0, iconText: '户' },
  { key: 'Networking, Communication & Remote', nameZh: '网络与远程', nameEn: 'Networking, Communication & Remote', count: 0, iconText: '网' },
  { key: 'Disks, Storage & Filesystems', nameZh: '磁盘与文件系统', nameEn: 'Disks, Storage & Filesystems', count: 0, iconText: '盘' },
  { key: 'System Info & Hardware', nameZh: '系统与硬件', nameEn: 'System Info & Hardware', count: 0, iconText: '系' },
  { key: 'Package & Installation Management', nameZh: '软件包管理', nameEn: 'Package & Installation Management', count: 0, iconText: '包' },
  { key: 'Development, Build & Debug', nameZh: '开发与调试', nameEn: 'Development, Build & Debug', count: 0, iconText: '开' },
  { key: 'Shell, Scripting & Environment', nameZh: 'Shell 与环境', nameEn: 'Shell, Scripting & Environment', count: 0, iconText: '壳' },
  { key: 'Graphics, Desktop, Games & Other', nameZh: '图形与多媒体', nameEn: 'Graphics, Desktop, Games & Other', count: 0, iconText: '图' },
  { key: CATEGORY_OTHER_KEY, nameZh: '其他', nameEn: 'Uncategorized', count: 0, iconText: '其' }
];

// 二级分类元数据，顺序对应 category_l3 编码里的二级序号
export const SUBCATEGORY_META: SubcategoryInfo[] = [
  { key: 'Browsing & Navigation', nameZh: '浏览与导航', nameEn: 'Browsing & Navigation', count: 0 },
  { key: 'Create, Modify & Move', nameZh: '创建、修改与移动', nameEn: 'Create, Modify & Move', count: 0 },
  { key: 'Search & Locate', nameZh: '搜索与定位', nameEn: 'Search & Locate', count: 0 },
  { key: 'Attributes & Comparison', nameZh: '属性与比较', nameEn: 'Attributes & Comparison', count: 0 },
  { key: 'Viewing & Editing', nameZh: '查看与编辑', nameEn: 'Viewing & Editing', count: 0 },
  { key: 'Filtering & Extraction', nameZh: '过滤与提取', nameEn: 'Filtering & Extraction', count: 0 },
  { key: 'Counting & Conversion', nameZh: '统计与转换', nameEn: 'Counting & Conversion', count: 0 },
  { key: 'Streams & Regex Tools', nameZh: '流与正则工具', nameEn: 'Streams & Regex Tools', count: 0 },
  { key: 'Archiving & Compression', nameZh: '归档与压缩', nameEn: 'Archiving & Compression', count: 0 },
  { key: 'Sync & Backup', nameZh: '同步与备份', nameEn: 'Sync & Backup', count: 0 },
  { key: 'Checksums & Recovery', nameZh: '校验与恢复', nameEn: 'Checksums & Recovery', count: 0 },
  { key: 'Process Monitoring', nameZh: '进程监控', nameEn: 'Process Monitoring', count: 0 },
  { key: 'Control & Signals', nameZh: '控制与信号', nameEn: 'Control & Signals', count: 0 },
  { key: 'Services & Boot', nameZh: '服务与启动', nameEn: 'Services & Boot', count: 0 },
  { key: 'Scheduling', nameZh: '任务调度', nameEn: 'Scheduling', count: 0 },
  { key: 'Users & Groups', nameZh: '用户与用户组', nameEn: 'Users & Groups', count: 0 },
  { key: 'Permissions & Ownership', nameZh: '权限与归属', nameEn: 'Permissions & Ownership', count: 0 },
  { key: 'Audit & Encryption', nameZh: '审计与加密', nameEn: 'Audit & Encryption', count: 0 },
  { key: 'Firewalls & Security Modules', nameZh: '防火墙与安全模块', nameEn: 'Firewalls & Security Modules', count: 0 },
  { key: 'Diagnostics & Probing', nameZh: '诊断与探测', nameEn: 'Diagnostics & Probing', count: 0 },
  { key: 'Configuration & Routing', nameZh: '配置与路由', nameEn: 'Configuration & Routing', count: 0 },
  { key: 'Transfer & Download', nameZh: '传输与下载', nameEn: 'Transfer & Download', count: 0 },
  { key: 'DNS & Remote Access', nameZh: '域名与远程访问', nameEn: 'DNS & Remote Access', count: 0 },
  { key: 'Partitioning & Formatting', nameZh: '分区与格式化', nameEn: 'Partitioning & Formatting', count: 0 },
  { key: 'Mounting & Checking', nameZh: '挂载与检查', nameEn: 'Mounting & Checking', count: 0 },
  { key: 'Logical Volumes & RAID', nameZh: '逻辑卷与 RAID', nameEn: 'Logical Volumes & RAID', count: 0 },
  { key: 'Quotas & Special Devices', nameZh: '配额与特殊设备', nameEn: 'Quotas & Special Devices', count: 0 },
  { key: 'Kernel & Distribution', nameZh: '内核与发行版', nameEn: 'Kernel & Distribution', count: 0 },
  { key: 'Hardware Detection', nameZh: '硬件检测', nameEn: 'Hardware Detection', count: 0 },
  { key: 'Resources & Logs', nameZh: '资源与日志', nameEn: 'Resources & Logs', count: 0 },
  { key: 'Time & Timezone', nameZh: '时间与时区', nameEn: 'Time & Timezone', count: 0 },
  { key: 'Debian Family', nameZh: 'Debian 系', nameEn: 'Debian Family', count: 0 },
  { key: 'RPM Family', nameZh: 'RPM 系', nameEn: 'RPM Family', count: 0 },
  { key: 'Arch & Others', nameZh: 'Arch 及其他', nameEn: 'Arch & Others', count: 0 },
  { key: 'Universal & Language Package Managers', nameZh: '通用与语言包管理器', nameEn: 'Universal & Language Package Managers', count: 0 },
  { key: 'Containers & Cloud Native', nameZh: '容器与云原生', nameEn: 'Containers & Cloud Native', count: 0 },
  { key: 'Compiling & Building', nameZh: '编译与构建', nameEn: 'Compiling & Building', count: 0 },
  { key: 'Version Control', nameZh: '版本控制', nameEn: 'Version Control', count: 0 },
  { key: 'Debugging & Profiling', nameZh: '调试与性能分析', nameEn: 'Debugging & Profiling', count: 0 },
  { key: 'Interpreters & Runtimes', nameZh: '解释器与运行时', nameEn: 'Interpreters & Runtimes', count: 0 },
  { key: 'AI & Agent Tooling', nameZh: 'AI 与智能体工具', nameEn: 'AI & Agent Tooling', count: 0 },
  { key: 'Mobile & Embedded Development', nameZh: '移动与嵌入式开发', nameEn: 'Mobile & Embedded Development', count: 0 },
  { key: 'Shell Builtins', nameZh: 'Shell 内建命令', nameEn: 'Shell Builtins', count: 0 },
  { key: 'Environment & Variables', nameZh: '环境与变量', nameEn: 'Environment & Variables', count: 0 },
  { key: 'Job Control & Sessions', nameZh: '作业控制与会话', nameEn: 'Job Control & Sessions', count: 0 },
  { key: 'Help & Manuals', nameZh: '帮助与手册', nameEn: 'Help & Manuals', count: 0 },
  { key: 'Graphics & Display', nameZh: '图形与显示', nameEn: 'Graphics & Display', count: 0 },
  { key: 'Multimedia Processing', nameZh: '多媒体处理', nameEn: 'Multimedia Processing', count: 0 },
  { key: 'Games & Fun', nameZh: '游戏与娱乐', nameEn: 'Games & Fun', count: 0 },
  { key: 'Typesetting, Docs & Fonts', nameZh: '排版、文档与字体', nameEn: 'Typesetting, Docs & Fonts', count: 0 }
];

// 一级分类 key → 当前语言显示名；未知 key 原样返回
export function categoryName(key: string, lang: Lang): string {
  for (const c of CATEGORY_L1_META) {
    if (c.key === key) {
      return lang === Lang.ZH ? c.nameZh : c.nameEn;
    }
  }
  if (key === '' || key === CATEGORY_OTHER_KEY) {
    return lang === Lang.ZH ? '其他' : 'Uncategorized';
  }
  return key;
}

// 二级分类 key → 当前语言显示名；未知 key 原样返回
export function subcategoryName(key: string, lang: Lang): string {
  for (const s of SUBCATEGORY_META) {
    if (s.key === key) {
      return lang === Lang.ZH ? s.nameZh : s.nameEn;
    }
  }
  return key;
}
