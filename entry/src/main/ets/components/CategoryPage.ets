import { CategoryInfo, CATEGORY_OTHER_KEY } from '../common/Categories';
import { CommandRepository } from '../data/CommandRepository';
import { AppTheme, ThemeColors, Lang } from '../common/Theme';

@Component
export struct CategoryPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onLangChanged') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @Consume('selectedL1') selectedL1: string = '';
  @Consume('selectedL2') selectedL2: string = '';
  @State categories: CategoryInfo[] = [];
  @State loading: boolean = true;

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
      this.categories = await CommandRepository.instance.listCategories(this.lang);
    } catch (err) {
      this.categories = [];
    }
    this.loading = false;
  }

  // 一级分类点击：普通分类进入二级列表；“其他”无二级，直接进命令列表
  private openCategory(cat: CategoryInfo): void {
    this.selectedL1 = cat.key;
    this.selectedL2 = '';
    if (cat.key === CATEGORY_OTHER_KEY) {
      this.pathStack.pushPathByName('CategoryDetail', cat.key);
    } else {
      this.pathStack.pushPathByName('Subcategory', cat.key);
    }
  }

  build() {
    Column() {
      Text(this.t('命令分类', 'Categories'))
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
        .width('100%')
        .padding({ left: 16, top: 16, bottom: 12 })

      if (this.loading) {
        Text(this.t('正在加载...', 'Loading...'))
          .fontSize(14).fontColor(this.colors().text3)
          .width('100%')
          .padding({ left: 16, top: 20 })
      }

      Grid() {
        ForEach(this.categories, (cat: CategoryInfo) => {
          GridItem() {
            Column({ space: 10 }) {
              Stack() {
                Text(cat.iconText)
                  .fontSize(18).fontWeight(FontWeight.Bold)
                  .fontColor(this.colors().accent)
              }
              .width(40).height(40).borderRadius(12)
              .backgroundColor(this.colors().accentSoft)

              Column({ space: 2 }) {
                Text(this.lang === Lang.ZH ? cat.nameZh : cat.nameEn)
                  .fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${cat.count}`)
                  .fontSize(12).fontColor(this.colors().text3).fontFamily('monospace')
              }
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding(14)
            .alignItems(HorizontalAlign.Start)
            .backgroundColor(this.colors().surface)
            .borderRadius(14)
            .border({ width: 1, color: this.colors().border })
            .onClick(() => {
              this.openCategory(cat);
            })
          }
        }, (cat: CategoryInfo) => cat.key)
      }
      .layoutWeight(1)
      .columnsTemplate('1fr 1fr')
      .columnsGap(10)
      .rowsGap(10)
      .padding({ left: 16, right: 16, bottom: 24 })
      .backgroundColor(this.colors().bg)
      .scrollBar(BarState.Off)
    }
    .width('100%').height('100%')
    .backgroundColor(this.colors().bg)
  }
}
