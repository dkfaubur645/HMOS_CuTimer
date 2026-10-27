import { window } from '@kit.ArkUI'

let cachedWindowStage: window.WindowStage | null = null

export function initWindowStage(ws: window.WindowStage): void {
  cachedWindowStage = ws
}

export function setKeepScreenOn(on: boolean): void {
  if (cachedWindowStage !== null) {
    try {
      const win: window.Window = cachedWindowStage.getMainWindowSync()
      win.setWindowKeepScreenOn(on, (err) => {
        if (err) {
          console.error('setWindowKeepScreenOn failed: ' + JSON.stringify(err))
        }
      })
    } catch (e) {
      console.error('setKeepScreenOn error: ' + JSON.stringify(e))
    }
  }
}
