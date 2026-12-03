import { Command, emptyCommand } from '../model/Command';
import { CommandRepository } from '../data/CommandRepository';
import { CommandCard } from './CommandCard';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { MenuButton } from './AppDrawer';

@Component
export struct FavoritesPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedCmd') selectedCmd: Command = emptyCommand();
  // 详情页收藏变更后自增，@Watch 触发列表刷新
  @Consume('favVersion') @Watch('onFavChanged') favVersion: number = 0;
  @State commands: Command[] = [];
  @State loading: boolean = true;
  @StorageProp('topInset') topInset: number = 0;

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
    this.loading = true;
    try {
      this.commands = await CommandRepository.instance.listFavorites(this.lang);
    } catch (err) {
      this.commands = [];
    }
    this.loading = false;
  }

  private async removeFav(id: string): Promise<void> {
    try {
      await CommandRepository.instance.removeFavorite(id);
      await this.loadData();
    } catch (err) {
      console.error('取消收藏失败');
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        MenuButton()
        Text(this.t('收藏', 'Favorites'))
          .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        Text(`${this.commands.length}`)
          .fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.colors().accent)
          .padding({ left: 10, right: 10, top: 3, bottom: 3 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(999)
        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 12 })

      if (this.loading) {
        Text(this.t('正在加载...', 'Loading...'))
          .fontSize(14).fontColor(this.colors().text3)
          .width('100%').textAlign(TextAlign.Center)
          .padding({ top: 40 })
      } else if (this.commands.length === 0) {
        Column({ space: 12 }) {
          Text('☆').fontSize(44).fontColor(this.colors().text3)
          Text(this.t('还没有收藏任何命令', 'No favorites yet'))
            .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
          Text(this.t('在命令详情页点击心形按钮，即可离线收藏',
            'Tap the heart on a command page to save it offline'))
            .fontSize(13.5).fontColor(this.colors().text3)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ top: 80, bottom: 80 })
      } else {
        Scroll() {
          Column() {
            ForEach(this.commands, (cmd: Command) => {
              CommandCard({
                cmd: cmd,
                showFavorite: true,
                onFavTap: () => { this.removeFav(cmd.id); }
              })
            }, (cmd: Command) => `${cmd.id}_${this.lang}`)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 110 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: this.topInset })
    .backgroundColor(this.colors().bg)
  }
}
