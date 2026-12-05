import { Command, emptyCommand } from '../model/Command';
import { CommandRepository } from '../data/CommandRepository';
import { CommandCard } from './CommandCard';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { MenuButton } from './AppDrawer';
import { MorphBarLogic } from './MorphTabBar';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { UserStore, FavKind, FavEntry } from '../data/UserStore';
import { PldbRepository } from '../data/PldbRepository';
import { OhosRepository } from '../data/OhosRepository';
import { FastapiRepository } from '../data/FastapiRepository';
import { SpringRepository } from '../data/SpringRepository';
import { PldbSummary } from '../model/Pldb';
import { OhosDoc } from '../model/Ohos';
import { FastapiPageSummary } from '../model/Fastapi';
import { SpringPageSummary } from '../model/Spring';

// 收藏/最近条目的统一展示行（跨五源）
class FavRowItem {
  kind: FavKind = FavKind.COMMAND;
  id: string = '';
  title: string = '';
  subtitle: string = '';
  // 仅 kind=command 有效：跳转 CommandDetail 需要 Command 对象
  cmd: Command = emptyCommand();
}

// 收藏分组：一个类型一组（command 组渲染 CommandCard，其余类型渲染通用行）
class FavKindGroup {
  kind: string = '';
  commands: Command[] = [];
  items: FavRowItem[] = [];
}

/**
 * 收藏页（个人中心）：全源统一收藏 + 最近浏览。
 *
 * 收藏按类型分组展示（命令 / 百科 / OHOS API / FastAPI / Spring Boot），
 * 命令组复用 CommandCard，其余类型渲染通用行（类型徽标 + 标题 + 副标题）；
 * 最近浏览区按查看时间倒序展示最近 20 条，可一键清空。
 * 悬空收藏（数据库已无该条目）静默跳过，不打断列表。
 */
@Component
export struct FavoritesPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedCmd') selectedCmd: Command = emptyCommand();
  // 详情页收藏变更后自增，@Watch 触发列表刷新
  @Consume('favVersion') @Watch('onFavChanged') favVersion: number = 0;
  @State groups: FavKindGroup[] = [];
  @State recents: FavRowItem[] = [];
  @State favCount: number = 0;
  @State loading: boolean = true;
  // 首次加载显示 loading，之后静默刷新（切回页签/收藏变更不闪烁）
  private loadedOnce: boolean = false;
  @StorageProp('topInset') topInset: number = 0;
  // 列表滚到底需预留：浮动页签栏 + 底部安全区（Index 按设备导航方式下发）
  @StorageProp('tabListTail') tabListTail: number = 100;
  // —— 底部形态栏联动：深滚收起为返回顶部箭头，回拉/回顶展开回页签 ——
  @StorageProp('activeListId') @Watch('onActiveListChanged') activeListId: string = '';
  @StorageProp('backTopMode') backTopMode: boolean = false;
  @StorageProp('backTopTick') @Watch('onBackTopTick') backTopTick: number = 0;
  private listId: string = 'fav';
  private lastScrollY: number = 0;
  // 列表触底弹簧回弹中：抑制「回拉展开」误判，避免底部栏形态反复抽动
  private bottomBounce: boolean = false;
  // 单向累计回拉/推动深度（vp）：方向反转清零对方；累计达果断深度才切换形态
  private pullUp: number = 0;
  private pullDown: number = 0;
  private scroller: Scroller = new Scroller();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  aboutToAppear(): void {
    this.loadData();
  }

  onLangChanged(): void {
    this.loadData();
  }

  onFavChanged(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    if (!this.loadedOnce) {
      this.loading = true;
    }
    try {
      const entries: FavEntry[] = await UserStore.instance.listAllFavorites();
      // 各类型 id 收集（listAllFavorites 已按收藏时间倒序）
      const order: string[] =
        [FavKind.COMMAND, FavKind.PLDB, FavKind.OHOS, FavKind.FASTAPI, FavKind.SPRING];
      const idsByKind: Map<string, string[]> = new Map<string, string[]>();
      for (const k of order) {
        idsByKind.set(k, []);
      }
      for (const e of entries) {
        const list: string[] | undefined = idsByKind.get(e.kind);
        if (list !== undefined) {
          list.push(e.itemId);
        }
      }
      const groups: FavKindGroup[] = [];
      let favCount: number = 0;
      // 命令组：复用 CommandRepository 中英合并逻辑
      const cmdIds: string[] = idsByKind.get(FavKind.COMMAND) ?? [];
      if (cmdIds.length > 0) {
        const commands: Command[] = await CommandRepository.instance.listFavorites(this.lang);
        if (commands.length > 0) {
          const g: FavKindGroup = new FavKindGroup();
          g.kind = FavKind.COMMAND;
          g.commands = commands;
          groups.push(g);
          favCount += commands.length;
        }
      }
      // 其余类型：逐组批量解析元数据
      const docKinds: string[] = [FavKind.PLDB, FavKind.OHOS, FavKind.FASTAPI, FavKind.SPRING];
      for (const k of docKinds) {
        const ids: string[] = idsByKind.get(k) ?? [];
        if (ids.length === 0) {
          continue;
        }
        const kindEntries: FavEntry[] = [];
        for (const id of ids) {
          const e: FavEntry = { kind: k, itemId: id, at: 0 };
          kindEntries.push(e);
        }
        const rows: FavRowItem[] = await this.resolveDocRows(kindEntries);
        if (rows.length > 0) {
          const g: FavKindGroup = new FavKindGroup();
          g.kind = k;
          g.items = rows;
          groups.push(g);
          favCount += rows.length;
        }
      }
      this.groups = groups;
      this.favCount = favCount;
      // 最近浏览（20 条上限）
      const recentEntries: FavEntry[] = await UserStore.instance.listRecentViews(20);
      this.recents = await this.resolveDocRows(recentEntries);
    } catch (err) {
      this.groups = [];
      this.recents = [];
      this.favCount = 0;
    }
    this.loadedOnce = true;
    this.loading = false;
  }

  // 跨源条目解析：同类型批量查元数据，按传入顺序返回；已删除/查不到的条目跳过
  private async resolveDocRows(entries: FavEntry[]): Promise<FavRowItem[]> {
    if (entries.length === 0) {
      return [];
    }
    // 涉及的类型（保持出现顺序）
    const kinds: string[] = [];
    const idsByKind: Map<string, string[]> = new Map<string, string[]>();
    for (const e of entries) {
      let list: string[] | undefined = idsByKind.get(e.kind);
      if (list === undefined) {
        list = [];
        idsByKind.set(e.kind, list);
        kinds.push(e.kind);
      }
      list.push(e.itemId);
    }
    const rowMap: Map<string, FavRowItem> = new Map<string, FavRowItem>();
    for (const kind of kinds) {
      const ids: string[] = idsByKind.get(kind) ?? [];
      if (ids.length === 0) {
        continue;
      }
      if (kind === FavKind.COMMAND) {
        const cmds: Command[] = await CommandRepository.instance.listByNames(ids, this.lang);
        for (const c of cmds) {
          const row: FavRowItem = new FavRowItem();
          row.kind = FavKind.COMMAND;
          row.id = c.id;
          row.title = c.name;
          row.subtitle = c.tagline;
          row.cmd = c;
          rowMap.set(kind + '|' + c.id, row);
        }
      } else if (kind === FavKind.PLDB) {
        const list: PldbSummary[] =
          await PldbRepository.instance.listSummariesByIds(ids, this.lang);
        for (const s of list) {
          const row: FavRowItem = new FavRowItem();
          row.kind = FavKind.PLDB;
          row.id = s.id;
          row.title = s.name;
          row.subtitle = s.summary !== '' ? s.summary : s.creators;
          rowMap.set(kind + '|' + s.id, row);
        }
      } else if (kind === FavKind.OHOS) {
        const docs: OhosDoc[] = await OhosRepository.instance.listDocsByIds(ids, this.lang);
        for (const d of docs) {
          const row: FavRowItem = new FavRowItem();
          row.kind = FavKind.OHOS;
          row.id = d.id;
          row.title = d.title;
          row.subtitle = d.kitDisplay;
          rowMap.set(kind + '|' + d.id, row);
        }
      } else if (kind === FavKind.FASTAPI) {
        const pages: FastapiPageSummary[] =
          await FastapiRepository.instance.listPagesByIds(ids, this.lang);
        for (const p of pages) {
          const row: FavRowItem = new FavRowItem();
          row.kind = FavKind.FASTAPI;
          row.id = p.id;
          row.title = p.title;
          row.subtitle = p.section;
          rowMap.set(kind + '|' + p.id, row);
        }
      } else if (kind === FavKind.SPRING) {
        const pages: SpringPageSummary[] =
          await SpringRepository.instance.listPagesByIds(ids, this.lang);
        for (const p of pages) {
          const row: FavRowItem = new FavRowItem();
          row.kind = FavKind.SPRING;
          row.id = p.id;
          row.title = p.title;
          row.subtitle = p.section;
          rowMap.set(kind + '|' + p.id, row);
        }
      }
    }
    const rows: FavRowItem[] = [];
    for (const e of entries) {
      const row: FavRowItem | undefined = rowMap.get(e.kind + '|' + e.itemId);
      if (row !== undefined) {
        rows.push(row);
      }
    }
    return rows;
  }

  private kindLabel(kind: string): string {
    if (kind === FavKind.COMMAND) {
      return this.t('Linux 命令', 'Linux Commands');
    }
    if (kind === FavKind.PLDB) {
      return this.t('程序语言百科', 'Languages');
    }
    if (kind === FavKind.OHOS) {
      return this.t('OpenHarmony API', 'OpenHarmony API');
    }
    if (kind === FavKind.FASTAPI) {
      return this.t('FastAPI 文档', 'FastAPI Docs');
    }
    return this.t('Spring Boot 文档', 'Spring Boot Docs');
  }

  private kindChip(kind: FavKind): string {
    if (kind === FavKind.COMMAND) {
      return 'CMD';
    }
    if (kind === FavKind.PLDB) {
      return 'PLDB';
    }
    if (kind === FavKind.OHOS) {
      return 'OHOS';
    }
    if (kind === FavKind.FASTAPI) {
      return 'FASTAPI';
    }
    return 'SPRING';
  }

  // 通用行跳转：按类型压入对应详情页
  private openRow(item: FavRowItem): void {
    Haptic.tap();
    if (item.kind === FavKind.COMMAND) {
      if (item.cmd.id === '') {
        return;
      }
      this.selectedCmd = item.cmd;
      this.pathStack.pushPathByName('CommandDetail', item.cmd);
      return;
    }
    if (item.kind === FavKind.PLDB) {
      this.pathStack.pushPathByName('PldbDetail', item.id);
      return;
    }
    if (item.kind === FavKind.OHOS) {
      this.pathStack.pushPathByName('OhosDoc', item.id);
      return;
    }
    if (item.kind === FavKind.FASTAPI) {
      this.pathStack.pushPathByName('FastapiDoc', item.id);
      return;
    }
    if (item.kind === FavKind.SPRING) {
      this.pathStack.pushPathByName('SpringDoc', item.id);
    }
  }

  private async removeCmdFav(id: string): Promise<void> {
    try {
      await CommandRepository.instance.removeFavorite(id);
      await this.loadData();
    } catch (err) {
      console.error('取消收藏失败');
    }
  }

  private async removeDocFav(item: FavRowItem): Promise<void> {
    try {
      await UserStore.instance.removeFavorite(item.kind, item.id);
      await this.loadData();
    } catch (err) {
      console.error('取消收藏失败');
    }
  }

  private async clearRecents(): Promise<void> {
    Haptic.tap();
    try {
      await UserStore.instance.clearRecentViews();
      await this.loadData();
    } catch (err) {
      console.error('清空最近浏览失败');
    }
  }

  private scrollToTop(): void {
    if (this.scroller.currentOffset() === undefined) {
      return;
    }
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { duration: 320, curve: Curve.Friction }
    });
  }

  private isActiveList(): boolean {
    return this.activeListId === this.listId;
  }

  // 列表滚动：深滚收缩底部栏为箭头；向上回拉或接近顶部立即展开回页签
  private onListScroll(): void {
    const y: number = this.scroller.currentOffset().yOffset;
    const dy: number = y - this.lastScrollY;
    this.lastScrollY = y;
    if (!this.isActiveList()) {
      return;
    }
    if (dy < 0) {
      this.pullUp += -dy;
      this.pullDown = 0;
    } else if (dy > 0) {
      this.pullDown += dy;
      this.pullUp = 0;
    }
    if (MorphBarLogic.shouldCollapse(this.backTopMode, y, this.pullDown)) {
      this.pullUp = 0;
      this.pullDown = 0;
      AppStorage.setOrCreate('backTopMode', true);
    } else if (MorphBarLogic.shouldExpand(this.backTopMode, y, this.pullUp, this.bottomBounce)) {
      this.pullUp = 0;
      this.pullDown = 0;
      AppStorage.setOrCreate('backTopMode', false);
    }
  }

  // 成为激活页（切 tab）：按当前滚动深度重算底部栏形态，并静默刷新最近浏览
  private onActiveListChanged(): void {
    if (!this.isActiveList()) {
      return;
    }
    this.lastScrollY = this.safeScrollY();
    this.pullUp = 0;
    this.pullDown = 0;
    AppStorage.setOrCreate('backTopMode', this.lastScrollY > MorphBarLogic.COLLAPSE_Y);
    // 详情页浏览后切回：最近浏览可能有新记录，静默刷新
    this.loadData();
  }

  // Scroller 未绑定组件（loading/空收藏分支无 Scroll）时 currentOffset() 返回 undefined，兜底为 0
  private safeScrollY(): number {
    if (this.scroller.currentOffset() === undefined) {
      return 0;
    }
    return this.scroller.currentOffset().yOffset;
  }

  // 底部栏箭头：平滑滚回顶部
  private onBackTopTick(): void {
    if (this.isActiveList()) {
      this.scrollToTop();
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        MenuButton()
        Text(this.t('收藏', 'Favorites'))
          .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        if (this.favCount > 0) {
          Text(`${this.favCount}`)
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.colors().accent)
            .padding({ left: 10, right: 10, top: 3, bottom: 3 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(999)
        }
        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 12 })

      if (this.loading) {
        Text(this.t('正在加载...', 'Loading...'))
          .fontSize(14).fontColor(this.colors().text3)
          .width('100%').textAlign(TextAlign.Center)
          .padding({ top: 40 })
      } else if (this.favCount === 0 && this.recents.length === 0) {
        Column({ space: 12 }) {
          Text('☆').fontSize(44).fontColor(this.colors().text3)
          Text(this.t('还没有收藏内容', 'No favorites yet'))
            .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
          Text(this.t('在任意详情页点击心形按钮收藏命令或文档，最近浏览也会显示在这里',
            'Tap the heart on any detail page to save it. Recent views appear here too'))
            .fontSize(13.5).fontColor(this.colors().text3)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ top: 80, bottom: 80, left: 32, right: 32 })
      } else {
        Scroll(this.scroller) {
          Column() {
            ForEach(this.groups, (g: FavKindGroup) => {
              Column() {
                this.GroupHeader(this.kindLabel(g.kind), g.commands.length + g.items.length)
                if (g.kind === FavKind.COMMAND) {
                  ForEach(g.commands, (cmd: Command) => {
                    CommandCard({
                      cmd: cmd,
                      showFavorite: true,
                      onFavTap: () => { this.removeCmdFav(cmd.id); }
                    })
                  }, (cmd: Command) => `fav_${cmd.id}_${this.lang}`)
                } else {
                  ForEach(g.items, (item: FavRowItem) => {
                    this.DocRow(item, false, true)
                  }, (item: FavRowItem) => `favg_${g.kind}_${item.id}_${this.lang}`)
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }, (g: FavKindGroup) =>
              `grp_${g.kind}_${g.commands.length}_${g.items.length}_${this.lang}`)

            if (this.recents.length > 0) {
              this.RecentHeader()
              ForEach(this.recents, (item: FavRowItem) => {
                this.DocRow(item, true, false)
              }, (item: FavRowItem) => `rec_${item.kind}_${item.id}_${this.lang}`)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: this.tabListTail })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Top)
        .onScroll(() => { this.onListScroll(); })
        .onScrollEdge((edge: Edge) => {
          if (edge === Edge.Bottom) {
            this.bottomBounce = true;
          }
        })
        .onScrollStop(() => { this.bottomBounce = false; this.pullUp = 0; this.pullDown = 0; })
      }
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: this.topInset })
    .backgroundColor(this.colors().bg)
  }

  // 收藏分组头：类型名 + 条数徽标
  @Builder
  GroupHeader(title: string, count: number) {
    Row({ space: 8 }) {
      Text(title)
        .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      Text(`${count}`)
        .fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.colors().accent)
        .padding({ left: 9, right: 9, top: 2, bottom: 2 })
        .backgroundColor(this.colors().accentSoft)
        .borderRadius(999)
      Blank()
    }
    .width('100%')
    .padding({ top: 6, bottom: 10 })
  }

  // 最近浏览头：条数徽标 + 一键清空
  @Builder
  RecentHeader() {
    Row({ space: 8 }) {
      Text(this.t('最近浏览', 'Recent'))
        .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
      Text(`${this.recents.length}`)
        .fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.colors().accent)
        .padding({ left: 9, right: 9, top: 2, bottom: 2 })
        .backgroundColor(this.colors().accentSoft)
        .borderRadius(999)
      Blank()
      Text(this.t('清空', 'Clear'))
        .fontSize(12.5).fontColor(this.colors().text3)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .onClick(() => { this.clearRecents(); })
    }
    .width('100%')
    .padding({ top: 18, bottom: 10 })
  }

  // 跨源通用行：类型徽标（最近浏览显示）+ 标题/副标题 + 心形移除（收藏组显示）
  @Builder
  DocRow(item: FavRowItem, showChip: boolean, canRemove: boolean) {
    Row({ space: 10 }) {
      if (showChip) {
        Text(this.kindChip(item.kind))
          .fontSize(9).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().accent)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(6)
      }
      Column({ space: 2 }) {
        Text(item.title)
          .fontSize(14.5).fontWeight(FontWeight.Bold)
          .fontColor(this.colors().text1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.subtitle !== '') {
          Text(item.subtitle)
            .fontSize(12).fontColor(this.colors().text3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (canRemove) {
        Stack() {
          SymbolGlyph($r('sys.symbol.heart_fill'))
            .fontSize(16).fontColor(['#F87171'])
        }
        .width(28).height(28)
        .onClick(() => { this.removeDocFav(item); })
      }

      Text('›').fontSize(18).fontColor(this.colors().text3)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .backgroundColor(this.colors().surface)
    .borderRadius(Ui.rBlock)
    .margin({ bottom: Ui.gapS })
    .onClick(() => { this.openRow(item); })
  }
}
