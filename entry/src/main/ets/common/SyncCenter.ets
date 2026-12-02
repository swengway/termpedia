/**
 * 命令数据同步状态中心。
 *
 * 全离线应用依赖应用商店随包推送新的 commands.*.json。每次应用更新/首次安装时，
 * 数据层会做一次增量比对（已存在的 id 自动跳过），期间通过 AppStorage 把进度
 * 广播给 Index 页面的“正在更新命令数据”对话框。
 *
 * 使用 AppStorage 的原因是：同步发生在 EntryAbility.onCreate 阶段，早于 UI 创建，
 * UI 创建后通过 @StorageLink 能直接读到当前进度，不会漏掉状态。
 */
export class SyncCenter {
  private static shown: boolean = false;

  /** 每次进程启动时重置，避免上一次的“完成”状态残留 */
  static reset(): void {
    SyncCenter.shown = false;
    AppStorage.setOrCreate('sync_running', false);
    AppStorage.setOrCreate('sync_done', false);
    AppStorage.setOrCreate('sync_phase', 0);
    AppStorage.setOrCreate('sync_percent', 0);
    AppStorage.setOrCreate('sync_added', 0);
    AppStorage.setOrCreate('sync_total', 0);
    AppStorage.setOrCreate('sync_file', 0);
    AppStorage.setOrCreate('sync_file_count', 0);
  }

  static isShown(): boolean {
    return SyncCenter.shown;
  }

  /** 确认有新数据需要写入时调用，拉起更新对话框 */
  static begin(): void {
    if (SyncCenter.shown) {
      return;
    }
    SyncCenter.shown = true;
    AppStorage.setOrCreate('sync_running', true);
    AppStorage.setOrCreate('sync_done', false);
    AppStorage.setOrCreate('sync_phase', 1);
    AppStorage.setOrCreate('sync_percent', 0);
    AppStorage.setOrCreate('sync_added', 0);
    AppStorage.setOrCreate('sync_total', 0);
    AppStorage.setOrCreate('sync_file', 0);
    AppStorage.setOrCreate('sync_file_count', 0);
  }

  static setPhase(phase: number): void {
    if (!SyncCenter.shown) {
      return;
    }
    AppStorage.setOrCreate('sync_phase', phase);
  }

  static setFile(index: number, count: number): void {
    if (!SyncCenter.shown) {
      return;
    }
    AppStorage.setOrCreate('sync_file', index);
    AppStorage.setOrCreate('sync_file_count', count);
  }

  static setTotal(total: number): void {
    if (!SyncCenter.shown) {
      return;
    }
    AppStorage.setOrCreate('sync_total', total);
  }

  static setAdded(added: number): void {
    if (!SyncCenter.shown) {
      return;
    }
    AppStorage.setOrCreate('sync_added', added);
  }

  static setPercent(percent: number): void {
    if (!SyncCenter.shown) {
      return;
    }
    const p = percent < 0 ? 0 : (percent > 100 ? 100 : Math.round(percent));
    AppStorage.setOrCreate('sync_percent', p);
  }

  static finish(): void {
    if (!SyncCenter.shown) {
      return;
    }
    AppStorage.setOrCreate('sync_percent', 100);
    AppStorage.setOrCreate('sync_phase', 4);
    AppStorage.setOrCreate('sync_running', false);
    AppStorage.setOrCreate('sync_done', true);
  }

  /** 同步失败：直接收起对话框，保留旧数据 */
  static abort(): void {
    SyncCenter.shown = false;
    AppStorage.setOrCreate('sync_running', false);
    AppStorage.setOrCreate('sync_done', false);
  }
}
