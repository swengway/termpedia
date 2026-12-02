import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Env } from '../common/Env';
import { Haptic } from '../common/Haptic';
import { uiMaterial } from '@kit.ArkUI';

@Component
struct SettingSwitchRow {
  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop isOn: boolean = false;
  @Prop rowEnabled: boolean = true;
  onToggle: (v: boolean) => void = () => {};

  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lightSense') lightSense: boolean = true;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private material(): uiMaterial.Material {
    try {
      return this.lightSense ? new uiMaterial.ImmersiveMaterial({}) : uiMaterial.Material.empty;
    } catch (err) {
      return uiMaterial.Material.empty;
    }
  }

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
        Text(this.desc).fontSize(12).fontColor(this.tc().text3)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)

      if (Env.api26()) {
        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(this.rowEnabled ? this.tc().accent : this.tc().text3)
          .enabled(this.rowEnabled)
          .systemMaterial(this.material())
          .onChange((v: boolean) => { this.onToggle(v); })
      } else {
        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(this.rowEnabled ? this.tc().accent : this.tc().text3)
          .enabled(this.rowEnabled)
          .onChange((v: boolean) => { this.onToggle(v); })
      }
    }
    .width('100%').padding(16)
    .opacity(this.rowEnabled ? 1 : 0.45)
    .backgroundColor(this.tc().surface)
    .borderRadius(18)
    .border({ width: 1, color: this.tc().border })
  }
}

@Component
export struct SettingsPage {
  @StorageLink('isDark') isDark: boolean = false;
  @StorageLink('lang') lang: Lang = Lang.ZH;
  @StorageLink('followSystemTheme') @Watch('onFollowChanged') followTheme: boolean = true;
  @StorageLink('systemDark') @Watch('onSystemDarkChanged') systemDark: boolean = false;
  @StorageLink('lightSense') lightSense: boolean = true;
  @StorageLink('pressGlow') pressGlow: boolean = true;
  @StorageLink('vibrateOn') vibrateOn: boolean = true;
  @StorageProp('topInset') topInset: number = 0;

  private tc(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private onFollowChanged(): void {
    if (this.followTheme) {
      this.isDark = this.systemDark;
    }
  }

  private onSystemDarkChanged(): void {
    if (this.followTheme) {
      this.isDark = this.systemDark;
    }
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(this.t('设置', 'Settings'))
          .fontSize(32).fontWeight(FontWeight.Bold).fontColor(this.tc().text1)
          .width('100%').padding({ top: 14 })

        // 外观
        Column({ space: 10 }) {
          Text(this.t('外观', 'Appearance'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          SettingSwitchRow({
            title: this.t('跟随系统', 'Follow system'),
            desc: this.t('自动跟随系统的深浅色模式', 'Match the system light / dark mode'),
            isOn: this.followTheme,
            onToggle: (v: boolean) => {
              Haptic.tap();
              this.followTheme = v;
              if (v) {
                this.isDark = this.systemDark;
              }
            }
          })
          SettingSwitchRow({
            title: this.t('深色模式', 'Dark mode'),
            desc: this.followTheme
              ? this.t('已跟随系统，关闭“跟随系统”后可手动切换',
                'Following system. Turn off Follow system to switch manually.')
              : this.t('切换亮色 / 暗色主题', 'Switch light / dark theme'),
            isOn: this.isDark,
            rowEnabled: !this.followTheme,
            onToggle: (v: boolean) => {
              Haptic.tap();
              if (!this.followTheme) {
                this.isDark = v;
              }
            }
          })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 效果与反馈
        Column({ space: 10 }) {
          Text(this.t('效果与反馈', 'Effects & feedback'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          SettingSwitchRow({
            title: this.t('沉浸光感', 'Immersive material'),
            desc: this.t('鸿蒙7 系统材质；低版本自动降级', 'HarmonyOS 7 system material, auto-degrades on older versions'),
            isOn: this.lightSense,
            onToggle: (v: boolean) => { Haptic.tap(); this.lightSense = v; }
          })
          SettingSwitchRow({
            title: this.t('按压光效', 'Press glow'),
            desc: this.t('按压卡片时柔和发光反馈', 'Soft glow when pressing cards'),
            isOn: this.pressGlow,
            onToggle: (v: boolean) => { Haptic.tap(); this.pressGlow = v; }
          })
          SettingSwitchRow({
            title: this.t('震动反馈', 'Haptic feedback'),
            desc: this.t('轻触操作时短促震动', 'Short vibration on touch actions'),
            isOn: this.vibrateOn,
            onToggle: (v: boolean) => { Haptic.tap(); this.vibrateOn = v; }
          })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 语言
        Column({ space: 10 }) {
          Text(this.t('语言', 'Language'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          Row() {
            Column({ space: 2 }) {
              Text(this.t('界面语言', 'Interface language'))
                .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tc().text1)
              Text(this.t('命令名保持英文原文', 'Command names stay original'))
                .fontSize(12).fontColor(this.tc().text3)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)

            Row({ space: 2 }) {
              this.LangChip(Lang.ZH, '中')
              this.LangChip(Lang.EN, 'EN')
            }
            .padding(3)
            .backgroundColor(this.tc().surface2)
            .borderRadius(999)
            .border({ width: 1, color: this.tc().border })
          }
          .width('100%').padding(16)
          .backgroundColor(this.tc().surface)
          .borderRadius(18)
          .border({ width: 1, color: this.tc().border })
        }
        .width('100%').alignItems(HorizontalAlign.Start)

        // 关于
        Column({ space: 10 }) {
          Text(this.t('关于', 'About'))
            .fontSize(13).fontColor(this.tc().text3).width('100%')
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Text(this.t('应用', 'App')).fontSize(14).fontColor(this.tc().text3)
              Text(this.t('令典 Termpedia', 'Termpedia'))
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)
            Row({ space: 12 }) {
              Text(this.t('数据来源', 'Data source')).fontSize(14).fontColor(this.tc().text3)
              Text('linux-command · LinuxCommandLibrary')
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)
            Row({ space: 12 }) {
              Text(this.t('运行方式', 'Mode')).fontSize(14).fontColor(this.tc().text3)
              Text(this.t('全离线', 'Fully offline'))
                .fontSize(13.5).fontColor(this.tc().text2)
                .layoutWeight(1).textAlign(TextAlign.End)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(VerticalAlign.Top)
          }
          .width('100%').padding(16)
          .backgroundColor(this.tc().surface)
          .borderRadius(18)
          .border({ width: 1, color: this.tc().border })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.topInset, bottom: 120 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('100%')
    .backgroundColor(this.tc().bg)
    .scrollBar(BarState.Off)
  }

  @Builder
  LangChip(l: Lang, label: string) {
    Text(label)
      .fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor(this.lang === l ? this.tc().accent : this.tc().text3)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(999)
      .backgroundColor(this.lang === l ? this.tc().surface : Color.Transparent)
      .onClick(() => { this.lang = l; })
  }
}
