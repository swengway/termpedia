import { uiMaterial } from '@kit.ArkUI';

/**
 * 沉浸光感材质：全特效配置。
 * ULTRA_THIN 最通透材质 + 光感交互反馈 + 交互形变 + 反色自适应 + 阴影，效果全部顶满。
 */
export class Effects {
  private static cached: uiMaterial.Material | null = null;

  static immersive(): uiMaterial.Material {
    if (Effects.cached !== null) {
      return Effects.cached;
    }
    try {
      Effects.cached = new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        colorInvert: true,
        applyShadow: true,
        interactive: true,
        lightEffect: { color: Color.White }
      });
    } catch (err) {
      Effects.cached = uiMaterial.Material.empty;
    }
    return Effects.cached;
  }
}
