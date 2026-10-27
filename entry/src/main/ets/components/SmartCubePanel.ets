import { common } from '@kit.AbilityKit'
import { SmartCubeDevice, SmartCubeSnapshot } from '../bluetooth/BleTypes'
import { smartCubeManager } from '../bluetooth/SmartCubeManager'
import SmartCube3D from './SmartCube3D'
import { storageHelper } from '../utils/storage'
import { immersiveCard, immersiveButton } from '../utils/immersiveMaterial'

@Component
export default struct SmartCubePanel {
  @StorageProp('smartCubeSnapshot') snapshot: SmartCubeSnapshot = new SmartCubeSnapshot()
  @StorageLink('smartCubeAutoTiming') autoTiming: boolean = true
  @StorageLink('smartCubeFollowGyro') followGyro: boolean = true
  @State selectedDevice: SmartCubeDevice | null = null
  @State mac: string = ''

  aboutToAppear(): void { smartCubeManager.init() }
  aboutToDisappear(): void { smartCubeManager.stopScan() }

  private confirmReset(): void {
    this.getUIContext().showAlertDialog({
      title: '重置魔方状态',
      message: '请先将实物魔方还原，并保持静止。重置会将魔方内部状态与 3D 显示校准为已还原，同时取消本次智能计时。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '实物已还原，重置', action: () => { smartCubeManager.resetState() } }
    })
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(this.snapshot.status)
          .fontSize(16)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        if (this.snapshot.connected) {
          Column({ space: 10 }) {
            Text(this.snapshot.name)
              .fontSize(20).fontWeight(FontWeight.Bold)
            SmartCube3D({ snapshot: this.snapshot, viewHeight: 220 })
            Text(`GAN Gen${this.snapshot.generation} · 电量 ${this.snapshot.battery < 0 ? '读取中' : this.snapshot.battery + '%'}`)
              .fontSize(14).fontColor($r('app.color.text_secondary'))
            Text(this.snapshot.synced ? (this.snapshot.solved ? '魔方已复原' : '魔方未复原') : '正在同步状态')
              .fontColor($r('app.color.primary_blue'))
            Text(`已接收 ${this.snapshot.moveCount} 次转动`)
              .fontSize(14)
            Text(this.snapshot.recentMoves || '转动魔方，检查实时动作')
              .fontFamily('monospace').fontSize(16).textAlign(TextAlign.Center)
            Row({ space: 12 }) {
              Button('刷新状态').attributeModifier(immersiveButton)
                .enabled(!this.snapshot.resetting).onClick(() => smartCubeManager.refresh())
              Button('断开连接').attributeModifier(immersiveButton).onClick(() => smartCubeManager.disconnect())
            }
            Button(this.snapshot.resetting ? '正在重置…' : '重置为已还原')
              .attributeModifier(immersiveButton)
              .enabled(!this.snapshot.resetting)
              .onClick(() => this.confirmReset())
          }
          .width('100%').padding(16).borderRadius(12)
          .backgroundColor($r('app.color.background_card'))
          .attributeModifier(immersiveCard)
        } else {
          Text('转动魔方唤醒蓝牙，并断开 CubeStation 等其他应用的连接。')
            .fontSize(14).fontColor($r('app.color.text_secondary')).width('100%')
          Button(this.snapshot.connecting ? '取消连接' : this.snapshot.scanning ? '停止搜索' : '搜索智能魔方')
            .width('100%')
            .onClick(() => {
              if (this.snapshot.connecting) smartCubeManager.disconnect()
              else if (this.snapshot.scanning) smartCubeManager.stopScan()
              else {
                const context = this.getUIContext().getHostContext() as common.UIAbilityContext
                smartCubeManager.startScan(context)
              }
            })
          ForEach(this.snapshot.devices, (device: SmartCubeDevice) => {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(device.name).fontSize(16)
                Text(`${device.brand} · ${device.rssi} dBm${device.supported ? '' : ' · 暂未适配'}`)
                  .fontSize(12).fontColor($r('app.color.text_hint'))
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Button(this.selectedDevice?.id === device.id ? '已选择' : '选择')
                .enabled(device.supported && !this.snapshot.connecting)
                .onClick(() => {
                  this.selectedDevice = device
                  this.mac = device.mac
                })
            }
            .width('100%').padding(12).borderRadius(12)
            .backgroundColor($r('app.color.background_card'))
          }, (device: SmartCubeDevice) => device.id)
          if (this.selectedDevice !== null) {
            Text(`连接 ${this.selectedDevice.name}`)
              .fontSize(16).width('100%')
            TextInput({ text: this.mac, placeholder: '蓝牙地址：留空尝试自动读取' })
              .maxLength(32).onChange((value: string) => this.mac = value)
            Text('如果同步失败，可填写 CubeStation 设备信息中的蓝牙地址，例如 AA:BB:CC:DD:EE:FF。')
              .fontSize(12).fontColor($r('app.color.text_hint')).width('100%')
            Button('连接魔方')
              .width('100%').enabled(!this.snapshot.connecting)
              .onClick(() => {
                if (this.selectedDevice !== null) smartCubeManager.connect(this.selectedDevice, this.mac)
              })
          }
        }

        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text('自动计时').fontSize(16)
            Text('按公式完成打乱后，下一转开始；自由打乱时点准备')
              .fontSize(12).fontColor($r('app.color.text_hint'))
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.autoTiming })
            .onChange((value: boolean) => {
              this.autoTiming = value
              storageHelper.setSmartCubeAutoTiming(value)
            })
        }.width('100%')
        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text('姿态跟随').fontSize(16)
            Text('3D 视图跟随实物方向，连接页与计时页同步生效')
              .fontSize(12).fontColor($r('app.color.text_hint'))
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.followGyro })
            .onChange((value: boolean) => {
              this.followGyro = value
              storageHelper.setSmartCubeFollowGyro(value)
            })
        }.width('100%')
        Text('当前优先适配 GAN（含 i4），按蓝牙服务自动识别 Gen2/3/4。奇艺、其他魔域协议待适配。')
          .fontSize(12).fontColor($r('app.color.text_hint')).width('100%')
      }
      .padding({ left: 24, right: 24, top: 12, bottom: 32 }).width('100%')
    }
    .width('100%').height('100%').scrollBar(BarState.Auto)
  }
}
