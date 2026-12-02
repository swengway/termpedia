import { Command, emptyCommand } from '../model/Command';
import { CommandRepository } from '../data/CommandRepository';
import { CommandCard } from './CommandCard';
import { categoryName, subcategoryName } from '../common/Categories';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { CommandDataSource } from '../common/CommandDataSource';

// 三级命令列表页：展示某个二级分类（或一级分类全部 / “其他”）下的命令
@Component
export struct CategoryDetailPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedCmd') selectedCmd: Command = emptyCommand();
  @Consume('selectedL1') l1Key: string = '';
  @Consume('selectedL2') l2Key: string = '';
  @State commands: Command[] = [];
  @State loading: boolean = true;
  @StorageProp('topInset') topInset: number = 0;

  private dataSource: CommandDataSource = new CommandDataSource();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  // 标题：有二级分类显示二级名，否则显示一级名（“全部”/“其他”场景）
  private pageTitle(): string {
    if (this.l2Key !== '') {
      return subcategoryName(this.l2Key, this.lang);
    }
    return categoryName(this.l1Key, this.lang);
  }

  aboutToAppear(): void {
    this.loadData();
  }

  onLangChanged(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    this.loading = true;
    try {
      this.commands = await CommandRepository.instance.listBySubcategory(this.l1Key, this.l2Key, this.lang);
    } catch (err) {
      this.commands = [];
    }
    this.dataSource.setItems(this.commands);
    this.loading = false;
  }

  build() {
    NavDestination() {
      Column() {
        Row() {
          Stack() {
            Text('‹').fontSize(28).fontColor(this.colors().text1)
          }
          .width(38).height(38).borderRadius(10)
          .onClick(() => { this.pathStack.pop(); })

          Text(this.pageTitle())
            .fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().accent)
            .layoutWeight(1).textAlign(TextAlign.Center)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text(`${this.commands.length}`)
            .fontSize(13).fontColor(this.colors().text3)
            .width(38).textAlign(TextAlign.Center)
        }
        .width('100%').height(56)
        .padding({ left: 8, right: 8 })

        if (this.loading) {
          Text('Loading...')
            .fontSize(14).fontColor(this.colors().text3)
            .margin({ top: 20 })
        }

        List() {
          LazyForEach(this.dataSource, (cmd: Command) => {
            ListItem() {
              CommandCard({ cmd: cmd })
            }
          }, (cmd: Command) => `${cmd.id}_${this.lang}`)
        }
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: 16 })
        .scrollBar(BarState.Off)
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset })
      .backgroundColor(this.colors().bg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
  }
}
