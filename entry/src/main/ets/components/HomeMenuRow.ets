import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Haptic } from '../common/Haptic';

interface HomeSectionItem {
  section: number;
  zh: string;
  en: string;
}

// 首页顶部横向菜单：横向 List 实现，选中项高亮 + 下划线指示。
// homeSection: 0 = 推荐（默认）, 1 = 百科, 2 = Linux 命令, 3 = OpenHarmony API, 4 = FastAPI 文档, 5 = Spring Boot 文档；后续新增内容在 sections 中追加新项即可。
// 板块切换（下方页面横滑 / 点按菜单）时菜单条同步滚动，把选中项带到可视区中央：
// 标签跟随页面一起移动，边缘标签（标签总宽超出顶栏中段时，如 OHOS API）完整露出，不再被裁一半。
@Component
export struct HomeMenuRow {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') @Watch('onMenuLayoutChanged') lang: Lang = Lang.ZH;
  @StorageLink('homeSection') @Watch('onSectionChanged') homeSection: number = 0;

  private sections: HomeSectionItem[] = [
    { section: 0, zh: '推荐', en: 'For You' },
    { section: 1, zh: '百科', en: 'Encyclopedia' },
    { section: 2, zh: 'Linux命令', en: 'Linux Commands' },
    { section: 3, zh: 'OHOS API', en: 'OHOS API' },
    { section: 4, zh: 'FastAPI', en: 'FastAPI' },
    { section: 5, zh: 'SpringBoot', en: 'Spring Boot' }
  ];
  private scroller: Scroller = new Scroller();

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  // 板块变化（下方页面横滑切页 / 点按菜单）：菜单条滚动到选中项并居中，与页面切换动画同步移动
  private onSectionChanged(): void {
    this.scroller.scrollToIndex(this.homeSection, true, ScrollAlign.CENTER);
  }

  // 语言切换后标签宽度变化：重新居中当前选中项
  private onMenuLayoutChanged(): void {
    this.scroller.scrollToIndex(this.homeSection, true, ScrollAlign.CENTER);
  }

  private select(section: number): void {
    if (this.homeSection === section) {
      return;
    }
    Haptic.tap();
    // 点击菜单项：与横滑一致，走平移 + 淡入淡出动画切换
    this.getUIContext().animateTo({ duration: 280, curve: Curve.Friction }, () => {
      this.homeSection = section;
    });
  }

  build() {
    List({ scroller: this.scroller }) {
      ForEach(this.sections, (item: HomeSectionItem) => {
        ListItem() {
          Column({ space: 5 }) {
            Text(this.lang === Lang.ZH ? item.zh : item.en)
              .fontSize(17)
              .fontWeight(this.homeSection === item.section ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.homeSection === item.section ? this.colors().accent : this.colors().text3)
            Row()
              .width(18)
              .height(3)
              .borderRadius(2)
              .backgroundColor(this.homeSection === item.section ? this.colors().accent : Color.Transparent)
          }
          .margin({ left: 15, right: 15 })
          .onClick(() => { this.select(item.section); })
        }
      }, (item: HomeSectionItem) => `${item.section}_${this.homeSection}_${this.lang}`)
    }
    .listDirection(Axis.Horizontal)
    .alignListItem(ListItemAlign.Center)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')
    .height(46)
    .onAppear(() => {
      // 首帧定位：当前选中项直接居中（不带动画，避免进场滑动）
      this.scroller.scrollToIndex(this.homeSection, false, ScrollAlign.CENTER);
    })
  }
}
