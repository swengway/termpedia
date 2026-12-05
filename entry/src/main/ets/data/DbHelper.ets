import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { resourceManager } from '@kit.LocalizationKit';
import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Lang } from '../common/Theme';
import { AppContext } from '../common/AppContext';
import { Logger } from '../common/Logger';

const EN_DB: string = 'termpedia_en.db';
const ZH_DB: string = 'termpedia_zh.db';
const SEED_ZIP: string = 'termpedia_db.zip';
const SEED_META: string = 'seed_meta.txt';

/**
 * 预置数据库管理（搜索架构 v2，随包 zip 压缩版）。
 *
 * 所有业务数据（commands / languages / search_doc 视图 / fts_search FTS5 索引）
 * 均由开发机 tools/build_db.py 构建并压缩为 termpedia_db.zip 随包发布
 * （rawfile 在 HAP 内零压缩存储，带裸库会使安装包高达 620MB；zip 后约 122MB）；
 * 设备端只做指纹比对 + 流式拷贝 zip + @ohos.zlib 原生解压
 * （官方途径 getRawFd 分块拷贝，rawfile fd 不能直接走 fileIo），
 * 不做 JSON 解析、不建索引、不逐条 INSERT。
 *
 * 指纹文件 seed_meta.txt 由构建脚本写入 rawfile，内容为 zip/库的 sha256；
 * 首次启动或指纹变化时重装整库，日常启动零开销。
 *
 * 升级路线：数据量大，后续版本走「增量包插入旧库」（各行已带 content_hash 对账），
 * 整库 zip 重装仅保留给首次安装与结构升级兜底。
 */
export class DbHelper {
  static readonly instance: DbHelper = new DbHelper();

  private static readonly LOG_TAG: string = 'DbHelper';

  private enStore: relationalStore.RdbStore | null = null;
  private zhStore: relationalStore.RdbStore | null = null;
  private readyPromise: Promise<void> | null = null;

  init(context: common.Context): Promise<void> {
    if (this.readyPromise === null) {
      this.readyPromise = this.doInit(context);
    }
    return this.readyPromise;
  }

  // 供页面在首次使用前等待就绪；可能早于 EntryAbility 的 init() 被调用，
  // 此时用全局上下文自行启动，避免拿到空库。
  async ready(): Promise<void> {
    if (this.readyPromise === null) {
      const ctx: common.UIAbilityContext | null = AppContext.get();
      if (ctx !== null) {
        this.init(ctx);
      }
    }
    if (this.readyPromise !== null) {
      await this.readyPromise;
    }
  }

  private async doInit(context: common.Context): Promise<void> {
    const started: number = Date.now();
    await this.ensureSeed(context);
    try {
      this.enStore = await relationalStore.getRdbStore(context, {
        name: EN_DB,
        securityLevel: relationalStore.SecurityLevel.S1
      });
    } catch (err) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'open en seed database failed');
      Logger.error('Db', '打开英文预置数据库失败', 'Failed to open English seed database');
    }
    try {
      this.zhStore = await relationalStore.getRdbStore(context, {
        name: ZH_DB,
        securityLevel: relationalStore.SecurityLevel.S1
      });
    } catch (err) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'open zh seed database failed');
      Logger.error('Db', '打开中文预置数据库失败', 'Failed to open Chinese seed database');
    }
    hilog.info(0x0000, DbHelper.LOG_TAG, 'seed db ready cost=%{public}dms', Date.now() - started);
  }

  async store(lang: Lang): Promise<relationalStore.RdbStore> {
    await this.ready();
    const s: relationalStore.RdbStore | null = lang === Lang.ZH ? this.zhStore : this.enStore;
    if (s === null) {
      throw new Error('数据库未初始化');
    }
    return s;
  }

  // 供导出功能使用：打开失败时返回 null 而不是抛异常
  async tryStore(lang: Lang): Promise<relationalStore.RdbStore | null> {
    try {
      return await this.store(lang);
    } catch (err) {
      return null;
    }
  }

  // ===== 预置库拷贝 =====

  // 指纹比对：seed_meta.txt 与沙箱标记一致且两个库文件都在，则跳过安装，首启/升级时整库重装
  private async ensureSeed(context: common.Context): Promise<void> {
    let meta: string = '';
    try {
      meta = await this.readSeedMeta(context);
    } catch (err) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'read seed meta failed');
    }
    if (meta === '') {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'seed meta missing, skip copy');
      return;
    }
    const markerPath: string = `${context.filesDir}/seed_meta.txt`;
    let marker: string = '';
    try {
      marker = fileIo.readTextSync(markerPath).trim();
    } catch (err) {
      marker = '';
    }
    if (marker === meta && !this.seedMissing(context)) {
      return;
    }
    const started: number = Date.now();
    Logger.info('Db', '检测到新版本预置数据库，开始安装…', 'New seed database detected, installing…');
    this.removeLegacyDbs(context);
    const ok: boolean = await this.installSeedZip(context);
    if (!ok) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'seed zip install failed');
      Logger.error('Db', '预置数据库安装失败', 'Seed database install failed');
      return;
    }
    this.writeMarker(markerPath, meta);
    hilog.info(0x0000, DbHelper.LOG_TAG, 'seed db installed cost=%{public}dms', Date.now() - started);
    Logger.info('Db', `预置数据库安装完成，耗时 ${Date.now() - started}ms`,
      `Seed database installed in ${Date.now() - started}ms`);
  }

  // 沙箱里两个库是否缺失（标记一致但库被部分清理时兜底重装）
  private seedMissing(context: common.Context): boolean {
    const dir: string = `${context.databaseDir}/rdb`;
    return !this.fileExists(`${dir}/${EN_DB}`) || !this.fileExists(`${dir}/${ZH_DB}`);
  }

  private fileExists(path: string): boolean {
    try {
      fileIo.accessSync(path);
      return true;
    } catch (err) {
      return false;
    }
  }

  private async readSeedMeta(context: common.Context): Promise<string> {
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent(SEED_META);
    return util.TextDecoder.create('utf-8').decodeToString(bytes).trim();
  }

  private writeMarker(path: string, content: string): void {
    try {
      const file: fileIo.File = fileIo.openSync(
        path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file);
    } catch (err) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'write seed marker failed');
    }
  }

  // 安装流程：rawfile zip → 流式拷贝到沙箱临时文件 → @ohos.zlib 原生解压到 rdb 目录 → 清理临时包
  private async installSeedZip(context: common.Context): Promise<boolean> {
    const destDir: string = `${context.databaseDir}/rdb`;
    this.ensureDir(destDir);
    const zipPath: string = `${context.filesDir}/${SEED_ZIP}`;
    const copyStart: number = Date.now();
    await this.copyRawfile(context, SEED_ZIP, zipPath);
    const unzipStart: number = Date.now();
    const copyCost: number = unzipStart - copyStart;
    Logger.info('Db', `压缩包拷贝完成 ${copyCost}ms，开始解压…`,
      `Seed zip copied in ${copyCost}ms, decompressing…`);
    try {
      // 目标目录必须已存在（ensureDir 保证）；zip 内同名文件直接覆盖
      await zlib.decompressFile(zipPath, destDir);
    } catch (err) {
      hilog.error(0x0000, DbHelper.LOG_TAG, 'decompress seed zip failed');
      Logger.error('Db', '压缩包解压失败', 'Seed zip decompress failed');
      return false;
    } finally {
      try {
        fileIo.unlinkSync(zipPath);
      } catch (err) {
        // 临时文件清理失败不影响安装结果
      }
    }
    const unzipCost: number = Date.now() - unzipStart;
    Logger.info('Db', `解压完成 ${unzipCost}ms（拷贝 ${copyCost}ms + 解压 ${unzipCost}ms）`,
      `Seed zip decompressed in ${unzipCost}ms (copy ${copyCost}ms + unzip ${unzipCost}ms)`);
    if (this.seedMissing(context)) {
      return false;
    }
    return true;
  }

  // 压缩包体积 100MB+：优先 getRawFd 流式分块拷贝（峰值内存 1MB），
  // 失败时回退 getRawFileContent 整体读入（rawfile fd 不能直接走 fileIo，
  // 但 getRawFd 返回的是 HAP 内真实文件偏移，可按 offset 分块读）
  private async copyRawfile(context: common.Context, name: string, destPath: string): Promise<void> {
    try {
      await this.copyByStream(context, name, destPath);
      return;
    } catch (err) {
      hilog.warn(0x0000, DbHelper.LOG_TAG, 'stream copy failed, fallback to whole copy');
    }
    await this.copyWhole(context, name, destPath);
  }

  private async copyByStream(context: common.Context, name: string, destPath: string): Promise<void> {
    const rawFd: resourceManager.RawFileDescriptor = await context.resourceManager.getRawFd(name);
    const file: fileIo.File = fileIo.openSync(
      destPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      const chunkSize: number = 1 << 20; // 1MB
      const buffer: ArrayBuffer = new ArrayBuffer(chunkSize);
      let done: number = 0;
      while (done < rawFd.length) {
        const want: number = Math.min(chunkSize, rawFd.length - done);
        const got: number = fileIo.readSync(rawFd.fd, buffer, { offset: rawFd.offset + done, length: want });
        if (got <= 0) {
          throw new Error('rawfile stream read incomplete');
        }
        fileIo.writeSync(file.fd, buffer, { length: got });
        done += got;
      }
    } finally {
      fileIo.closeSync(file);
      context.resourceManager.closeRawFd(name).catch(() => {
      });
    }
  }

  private async copyWhole(context: common.Context, name: string, destPath: string): Promise<void> {
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent(name);
    const file: fileIo.File = fileIo.openSync(
      destPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, bytes.buffer, { offset: 0, length: bytes.length });
    } finally {
      fileIo.closeSync(file);
    }
  }

  private ensureDir(path: string): void {
    try {
      fileIo.mkdirSync(path);
    } catch (err) {
      // 目录已存在
    }
  }

  // 清理旧架构遗留的设备端构建库（JSON 时代产物），释放约百 MB 空间
  private removeLegacyDbs(context: common.Context): void {
    const legacy: string[] = ['en.db', 'zh.db', 'pldb.db', 'pldb_zh.db'];
    const dir: string = `${context.databaseDir}/rdb`;
    for (const name of legacy) {
      const suffixes: string[] = ['', '-wal', '-shm'];
      for (const suffix of suffixes) {
        const path: string = `${dir}/${name}${suffix}`;
        try {
          fileIo.unlinkSync(path);
          Logger.info('Db', `清理旧数据库文件：${name}${suffix}`, `Removed legacy db file: ${name}${suffix}`);
        } catch (err) {
          // 文件不存在，忽略
        }
      }
    }
  }
}
