import { AppTheme, ThemeColors, Lang } from './Theme';

/**
 * 全局设计基线：所有尺寸/字号只从这里取，组件内不再写魔法数字。
 */
export class Ui {
  static readonly padPage: number = 16;
  static readonly gapS: number = 8;
  static readonly gapM: number = 12;
  static readonly navH: number = 56;
  static readonly hit: number = 44;        // 最小触控热区

  static readonly rCard: number = 20;
  static readonly rBlock: number = 14;
  static readonly rChip: number = 10;

  static readonly fsLabel: number = 10.5;
  static readonly fsBody: number = 12.5;
  static readonly fsRow: number = 15;
  static readonly fsTitle: number = 17;
  static readonly fsPage: number = 22;
  static readonly fsHero: number = 27;

  static colors(isDark: boolean): ThemeColors {
    return isDark ? AppTheme.dark : AppTheme.light;
  }

  static t(lang: Lang, zh: string, en: string): string {
    return lang === Lang.ZH ? zh : en;
  }

  /**
   * ArkUI 颜色格式是 #AARRGGBB（alpha 在前），不是 CSS 的 #RRGGBBAA。
   * 玻璃/毛玻璃效果全靠这个函数生成半透层。
   */
  static a(hex: string, alpha: number): string {
    const h: string = hex.replace('#', '');
    const rgb: string = h.length === 8 ? h.substring(2) : h;
    const v: number = Math.round(Ui.clamp01(alpha) * 255);
    const a2: string = v.toString(16).toUpperCase().padStart(2, '0');
    return '#' + a2 + rgb;
  }

  static clamp01(v: number): number {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }
}