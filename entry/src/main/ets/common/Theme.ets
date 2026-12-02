export enum Lang {
  ZH = 'zh',
  EN = 'en'
}

export interface ThemeColors {
  bg: string;
  surface: string;
  surface2: string;
  text1: string;
  text2: string;
  text3: string;
  border: string;
  accent: string;
  accentSoft: string;
  amber: string;
  amberBg: string;
}

// 对应 HTML 里的两组 CSS 变量
export class AppTheme {
  static readonly light: ThemeColors = {
    bg: '#F2F2F7',
    surface: '#FFFFFF',
    surface2: '#EEF0F4',
    text1: '#111318',
    text2: '#4B5563',
    text3: '#8E95A3',
    border: '#E4E7EC',
    accent: '#2F5BFF',
    accentSoft: '#E9F0FF',
    amber: '#B45309',
    amberBg: '#FFF7E6'
  };

  static readonly dark: ThemeColors = {
    bg: '#0E1014',
    surface: '#161A21',
    surface2: '#1C212A',
    text1: '#E8EAED',
    text2: '#A3ACB8',
    text3: '#6D7683',
    border: '#262C37',
    accent: '#5B8CFF',
    accentSoft: '#1C2942',
    amber: '#FBBF24',
    amberBg: '#2B2413'
  };
}