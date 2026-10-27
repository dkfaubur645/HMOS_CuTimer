import { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'

class ImmersiveCardModifier implements AttributeModifier<CommonAttribute> {
  private interactive: boolean
  private checked: boolean = false
  private material: uiMaterial.Material | undefined = undefined

  constructor(interactive: boolean) { this.interactive = interactive }

  applyNormalAttribute(instance: CommonAttribute): void {
    // The version check must precede access to API 26 exports on older systems.
    if (deviceInfo.sdkApiVersion < 26) return
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (!this.checked) {
        this.checked = true
        try {
          if (uiMaterial.isImmersiveMaterialSupported()) {
            this.material = new uiMaterial.ImmersiveMaterial({
              style: this.interactive ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.REGULAR,
              interactive: this.interactive,
              lightEffect: this.interactive ? { color: undefined } : null
            })
          }
        } catch (_) { this.material = undefined }
      }
      if (this.material !== undefined) instance.systemMaterial(this.material)
    }
  }
}

export const immersiveCard: AttributeModifier<CommonAttribute> = new ImmersiveCardModifier(false)
export const immersiveButton: AttributeModifier<CommonAttribute> = new ImmersiveCardModifier(true)
