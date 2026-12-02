import { SubcategoryInfo, categoryName } from '../common/Categories';
import { CommandRepository } from '../data/CommandRepository';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';

// 二级分类页：顶部“全部”入口 + 该一级分类下的子分类列表
@Component
export struct SubcategoryPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedL1') l1Key: string = '';
  @Consume('selectedL2') selectedL2: string = '';
  @State subcategories: SubcategoryInfo[] = [];
  @State totalCount: number = 0;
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

  private async loadData(): Promise<void> {
    this.loading = true;
    try {
      this.subcategories = await CommandRepository.instance.listSubcategories(this.l1Key, this.lang);
      let sum = 0;
      for (const sub of this.subcategories) {
        sum += sub.count;
      }
      this.totalCount = sum;
    } catch (err) {
      this.subcategories = [];
      this.totalCount = 0;
    }
    this.loading = false;
  }

  // 进入命令列表：l2 为空串代表该一级分类下的全部命令
  private openCommands(l2Key: string): void {
    this.selectedL2 = l2Key;
    this.pathStack.pushPathByName('CategoryDetail', l2Key);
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

          Text(categoryName(this.l1Key, this.lang))
            .fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().accent)
            .layoutWeight(1).textAlign(TextAlign.Center)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text(`${this.totalCount}`)
            .fontSize(13).fontColor(this.colors().text3)
            .width(38).textAlign(TextAlign.Center)
        }
        .width('100%').height(56)
        .padding({ left: 8, right: 8 })

        if (this.loading) {
          Text(this.t('正在加载...', 'Loading...'))
            .fontSize(14).fontColor(this.colors().text3)
            .margin({ top: 20 })
        }

        Scroll() {
          Column() {
            // “全部”入口：主色突出
            Row({ space: 12 }) {
              Stack() {
                Text(this.t('全', 'A'))
                  .fontSize(16).fontWeight(FontWeight.Bold)
                  .fontColor(this.colors().accent)
              }
              .width(36).height(36).borderRadius(10)
              .backgroundColor(this.colors().accentSoft)

              Text(this.t('全部命令', 'All commands'))
                .fontSize(15).fontWeight(FontWeight.Bold)
                .fontColor(this.colors().accent)
                .layoutWeight(1)

              Text(`${this.totalCount}`)
                .fontSize(13).fontColor(this.colors().accent).fontFamily('monospace')

              Text('›').fontSize(16).fontColor(this.colors().text3)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .backgroundColor(this.colors().accentSoft)
            .borderRadius(14)
            .border({ width: 1, color: this.colors().border })
            .margin({ bottom: 12 })
            .onClick(() => { this.openCommands(''); })

            // 子分类列表
            ForEach(this.subcategories, (sub: SubcategoryInfo) => {
              Row({ space: 12 }) {
                Text(this.lang === Lang.ZH ? sub.nameZh : sub.nameEn)
                  .fontSize(15).fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().text1)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Text(`${sub.count}`)
                  .fontSize(13).fontColor(this.colors().text3).fontFamily('monospace')

                Text('›').fontSize(16).fontColor(this.colors().text3)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 14, bottom: 14 })
              .backgroundColor(this.colors().surface)
              .borderRadius(14)
              .border({ width: 1, color: this.colors().border })
              .margin({ bottom: 10 })
              .onClick(() => { this.openCommands(sub.key); })
            }, (sub: SubcategoryInfo) => sub.key)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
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
