import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

// 日志级别：0 信息 / 1 警告 / 2 错误
export enum AppLogLevel {
  INFO = 0,
  WARN = 1,
  ERROR = 2
}

// 一条结构化日志记录（从日志文件解析而来）
// zh/en 为双语内容，按界面当前语言展示；msg 为旧格式遗留字段，仅作兜底
export class AppLogEntry {
  time: number = 0;
  level: number = AppLogLevel.INFO;
  tag: string = '';
  zh: string = '';
  en: string = '';
  msg: string = '';
}

// 单行 JSONL 反序列化后的原始形状（字段是否齐全未知，逐个校验）
interface LogLineRaw {
  t?: number;
  l?: number;
  tag?: string;
  zh?: string;
  en?: string;
  msg?: string;
}

/**
 * 应用内结构化文件日志（中英双语）。
 *
 * - 每条记录一行 JSON（JSONL）：{"t":毫秒时间戳,"l":级别,"tag":"标签","zh":"中文","en":"英文"}；
 * - 写入应用沙箱 filesDir/applog/app.log，日志查看页按当前语言解析展示；
 * - 文件上限 10MB：追加前检查，超出则自动淘汰最旧的一半（按行边界裁剪），
 *   保证日志永远只有"最近"的内容且不无限膨胀。
 */
export class Logger {
  // 日志文件空间上限：超过即淘汰最旧的记录
  static readonly MAX_BYTES: number = 10 * 1024 * 1024;
  // 淘汰后保留的字节数（约一半），旧日志被顶掉，新日志继续追加
  private static readonly KEEP_BYTES: number = 5 * 1024 * 1024;

  private static dirPath: string = '';
  private static filePath: string = '';
  private static size: number = -1; // -1 表示尚未统计
  private static encoder: util.TextEncoder = new util.TextEncoder();
  private static decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  static init(context: common.Context): void {
    try {
      Logger.dirPath = `${context.filesDir}/applog`;
      // 部分系统版本 accessSync 对不存在的路径会抛 13900002，这里独立捕获后再判断
      if (!Logger.dirExists()) {
        try {
          fileIo.mkdirSync(Logger.dirPath, true);
        } catch (err) {
          // 目录已存在（EEXIST）等情形忽略，下面再校验一次
        }
      }
      if (!Logger.dirExists()) {
        Logger.filePath = '';
        hilog.error(0x0000, 'Logger', 'init failed: applog dir unavailable');
        return;
      }
      Logger.filePath = `${Logger.dirPath}/app.log`;
      Logger.size = Logger.statSize();
      hilog.info(0x0000, 'Logger', 'init ok, path=%{public}s size=%{public}d',
        Logger.filePath, Logger.size);
    } catch (err) {
      // 目录创建失败时禁用文件日志，业务不受影响
      Logger.filePath = '';
      hilog.error(0x0000, 'Logger', 'init error: %{public}s', JSON.stringify(err));
    }
  }

  static info(tag: string, zh: string, en: string): void {
    Logger.write(AppLogLevel.INFO, tag, zh, en);
  }

  static warn(tag: string, zh: string, en: string): void {
    Logger.write(AppLogLevel.WARN, tag, zh, en);
  }

  static error(tag: string, zh: string, en: string): void {
    Logger.write(AppLogLevel.ERROR, tag, zh, en);
  }

  // 当前日志文件字节数（失败按 0 处理）
  static byteSize(): number {
    if (Logger.filePath === '') {
      return 0;
    }
    if (Logger.size < 0) {
      Logger.size = Logger.statSize();
    }
    return Logger.size < 0 ? 0 : Logger.size;
  }

  /**
   * 读取最近的日志记录（时间从旧到新）。
   * 文件最多 10MB，整读 + 逐行 JSON.parse，超量时只保留最新 count 条。
   */
  static readRecent(count: number): AppLogEntry[] {
    const out: AppLogEntry[] = [];
    if (Logger.filePath === '' || Logger.byteSize() <= 0) {
      return out;
    }
    let text: string = '';
    try {
      const size: number = Logger.byteSize();
      const file: fileIo.File = fileIo.openSync(Logger.filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const buf: ArrayBuffer = new ArrayBuffer(size);
        fileIo.readSync(file.fd, buf);
        text = Logger.decoder.decodeToString(new Uint8Array(buf));
      } finally {
        fileIo.closeSync(file);
      }
    } catch (err) {
      hilog.error(0x0000, 'Logger', 'readRecent error: %{public}s', JSON.stringify(err));
      return out;
    }
    const lines: string[] = text.split('\n');
    const all: AppLogEntry[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line === '') {
        continue;
      }
      let raw: LogLineRaw | null = null;
      try {
        raw = JSON.parse(line) as LogLineRaw;
      } catch (err) {
        raw = null;
      }
      if (raw === null || typeof raw.t !== 'number') {
        continue;
      }
      const e: AppLogEntry = new AppLogEntry();
      e.time = raw.t;
      e.level = typeof raw.l === 'number' ? raw.l : AppLogLevel.INFO;
      e.tag = typeof raw.tag === 'string' ? raw.tag : '';
      e.zh = typeof raw.zh === 'string' ? raw.zh : '';
      e.en = typeof raw.en === 'string' ? raw.en : '';
      e.msg = typeof raw.msg === 'string' ? raw.msg : '';
      all.push(e);
    }
    const start: number = Math.max(0, all.length - count);
    for (let i = start; i < all.length; i++) {
      out.push(all[i]);
    }
    return out;
  }

  // 清空全部日志（日志查看页"清空"按钮）
  static clear(): void {
    if (Logger.filePath === '') {
      return;
    }
    try {
      const file: fileIo.File = fileIo.openSync(Logger.filePath,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.closeSync(file);
      Logger.size = 0;
    } catch (err) {
      // 清空失败忽略，下次写入会继续尝试
    }
  }

  // ===== 内部 =====

  private static write(level: number, tag: string, zh: string, en: string): void {
    if (Logger.filePath === '') {
      return;
    }
    const line: string = JSON.stringify({
      t: Date.now(), l: level, tag: tag, zh: zh, en: en
    }) + '\n';
    try {
      const bytes: number = Logger.encoder.encodeInto(line).byteLength;
      if (Logger.byteSize() + bytes > Logger.MAX_BYTES) {
        const before: number = Logger.byteSize();
        if (!Logger.rotate()) {
          return;
        }
        Logger.info('Logger',
          `日志文件超过 10MB，已淘汰最旧记录 ${before - Logger.byteSize()} 字节`,
          `Log file exceeded 10MB, evicted ${before - Logger.byteSize()} bytes of oldest records`);
      }
      const file: fileIo.File = fileIo.openSync(Logger.filePath,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.APPEND | fileIo.OpenMode.CREATE);
      try {
        fileIo.writeSync(file.fd, line);
      } finally {
        fileIo.closeSync(file);
      }
      Logger.size = Logger.byteSize() + bytes;
    } catch (err) {
      // 单条日志写入失败不影响业务，但要在 hilog 留痕方便排查
      hilog.error(0x0000, 'Logger', 'write error: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 淘汰最旧日志：从文件末尾按 UTF-8 字节数回算保留点，再对齐到行边界后重写。
   * 成功返回 true；失败返回 false（调用方放弃本次追加，避免文件无限膨胀）。
   */
  private static rotate(): boolean {
    try {
      const size: number = Logger.byteSize();
      if (size <= 0) {
        return true;
      }
      let text: string = '';
      const rf: fileIo.File = fileIo.openSync(Logger.filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const buf: ArrayBuffer = new ArrayBuffer(size);
        fileIo.readSync(rf.fd, buf);
        text = Logger.decoder.decodeToString(new Uint8Array(buf));
      } finally {
        fileIo.closeSync(rf);
      }
      // 从末尾回算保留 KEEP_BYTES 字节的起点（按字符的 UTF-8 宽度累计）
      let acc: number = 0;
      let cut: number = text.length;
      for (let i = text.length - 1; i >= 0; i--) {
        acc += Logger.charBytes(text.charCodeAt(i));
        if (acc > Logger.KEEP_BYTES) {
          cut = i + 1;
          break;
        }
      }
      // 对齐到完整行边界：保留区间内第一个换行之后的内容
      const nl: number = text.indexOf('\n', cut);
      const kept: string = nl >= 0 ? text.substring(nl + 1) : text;
      const wf: fileIo.File = fileIo.openSync(Logger.filePath,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(wf.fd, kept);
      } finally {
        fileIo.closeSync(wf);
      }
      Logger.size = Logger.encoder.encodeInto(kept).byteLength;
      return true;
    } catch (err) {
      hilog.error(0x0000, 'Logger', 'rotate error: %{public}s', JSON.stringify(err));
      return false;
    }
  }

  // 目录是否存在：accessSync 可能对不存在路径抛异常，抛错时再用 statSync 复核（目录也可 stat）
  private static dirExists(): boolean {
    try {
      return fileIo.accessSync(Logger.dirPath);
    } catch (err) {
      try {
        fileIo.statSync(Logger.dirPath);
        return true;
      } catch (err2) {
        return false;
      }
    }
  }

  // 单个字符的 UTF-8 字节宽度（用于按字节回算保留点）
  private static charBytes(code: number): number {
    if (code < 0x80) {
      return 1;
    }
    if (code < 0x800) {
      return 2;
    }
    if (code < 0x10000) {
      return 3;
    }
    return 4;
  }

  private static statSize(): number {
    if (Logger.filePath === '') {
      return 0;
    }
    try {
      return fileIo.statSync(Logger.filePath).size;
    } catch (err) {
      return 0; // 文件尚不存在
    }
  }
}
