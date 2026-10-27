import { CubeType } from '../models/types'
import { storageHelper } from '../utils/storage'
import SmartCubePanel from './SmartCubePanel'
import { SmartCubeSnapshot } from '../bluetooth/BleTypes'

const notationOptions: SelectOption[] = [
  { value: '英 WCA' },
  { value: '孙中' }
]

const allCubeTypes: CubeType[] = [
  CubeType.TWO,
  CubeType.THREE,
  CubeType.FOUR,
  CubeType.FIVE,
  CubeType.PYRA,
  CubeType.MEGA,
  CubeType.SKEWB,
  CubeType.SQ1
]

const cubeTypeOptions: SelectOption[] = [
  { value: CubeType.TWO },
  { value: CubeType.THREE },
  { value: CubeType.FOUR },
  { value: CubeType.FIVE },
  { value: CubeType.PYRA },
  { value: CubeType.MEGA },
  { value: CubeType.SKEWB },
  { value: CubeType.SQ1 }
]

@Component
export default struct MorePage {
  @Link currentCubeType: CubeType
  @StorageProp('observationEnabled') observationEnabled: boolean = true
  @StorageProp('showScramble') showScramble: boolean = true
  @StorageProp('scrambleNotation') scrambleNotation: string = 'english'
  @StorageProp('showPenaltyDialog') showPenaltyDialog: boolean = false
  @StorageProp('smartCubeSnapshot') smartCube: SmartCubeSnapshot = new SmartCubeSnapshot()
  @State showSmartCubeSheet: boolean = false

  @Builder
  smartCubeSheet() {
    SmartCubePanel()
  }

  build() {
    Scroll() {
      Column() {
        // 标题
        Text('设置')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .margin(20)

        // 设置项列表
        Column() {
          Row() {
            Text('智能魔方').fontSize(16)
            Text(this.smartCube.connected ? this.smartCube.name : '连接 GAN / i4')
              .fontSize(14).fontColor($r('app.color.text_secondary'))
          }
          .width('100%').height(56).padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)
          .onClick(() => this.showSmartCubeSheet = true)
          .bindSheet($$this.showSmartCubeSheet, this.smartCubeSheet(), {
            height: SheetSize.LARGE,
            preferType: SheetType.CENTER,
            title: { title: '智能魔方' },
            showClose: true,
            enableOutsideInteractive: false
          })
          Divider()

          // 魔方类型选择 - 使用 Select 组件替代 ActionSheet
          Row() {
            Text('魔方类型')
              .fontSize(16)
            Select(cubeTypeOptions)
              .selected(allCubeTypes.indexOf(this.currentCubeType))
              .value(this.currentCubeType)
              .font({ size: 16 })
              .fontColor($r('app.color.text_secondary'))
              .onSelect((index: number) => {
                this.currentCubeType = allCubeTypes[index]
                storageHelper.setCurrentCubeType(allCubeTypes[index])
              })
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)

          Divider()

          // 显示打乱公式开关
          Row() {
            Column({ space: 4 }) {
              Text('显示打乱公式')
                .fontSize(16)
              Text('关闭后计时页不显示公式，可自由打乱')
                .fontSize(13)
                .fontColor($r('app.color.text_hint'))
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.showScramble })
              .selectedColor($r('app.color.primary_blue'))
              .onChange((isOn: boolean) => {
                storageHelper.setShowScramble(isOn)
                AppStorage.set<boolean>('showScramble', isOn)
              })
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)

          Divider()

          // WCA观察功能开关
          Row() {
            Column({ space: 4 }) {
              Text('WCA观察模式')
                .fontSize(16)
              Text('打乱后15秒观察时间，点击跳过')
                .fontSize(13)
                .fontColor($r('app.color.text_hint'))
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.observationEnabled })
              .selectedColor($r('app.color.primary_blue'))
              .onChange((isOn: boolean) => {
                storageHelper.setObservationEnabled(isOn)
                AppStorage.set<boolean>('observationEnabled', isOn)
              })
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)

          Divider()

          // 打乱公式显示记法
          Row() {
            Column({ space: 4 }) {
              Text('公式显示记法')
                .fontSize(16)
              Text('仅对二阶/三阶生效，切换英/孙中标记')
                .fontSize(13)
                .fontColor($r('app.color.text_hint'))
            }
            .alignItems(HorizontalAlign.Start)
            Select(notationOptions)
              .selected(this.scrambleNotation === 'english' ? 0 : 1)
              .value(this.scrambleNotation === 'english' ? '英 WCA' : '孙中')
              .font({ size: 14 })
              .fontColor($r('app.color.text_secondary'))
              .onSelect((index: number) => {
                const value: string = index === 0 ? 'english' : 'sun'
                this.scrambleNotation = value
                storageHelper.setScrambleNotation(value)
                AppStorage.set<string>('scrambleNotation', value)
              })
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)

          Divider()

          // 计时后惩罚弹窗开关
          Row() {
            Column({ space: 4 }) {
              Text('计时后惩罚弹窗')
                .fontSize(16)
              Text('计时结束后弹出选择无/+2/DNF/放弃')
                .fontSize(13)
                .fontColor($r('app.color.text_hint'))
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.showPenaltyDialog })
              .selectedColor($r('app.color.primary_blue'))
              .onChange((isOn: boolean) => {
                storageHelper.setShowPenaltyDialog(isOn)
                AppStorage.set<boolean>('showPenaltyDialog', isOn)
              })
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)

          Divider()

          // 清空当前类型记录
          Row() {
            Text('清空当前类型记录')
              .fontSize(16)
            Text('删除所有 ' + this.currentCubeType + ' 记录')
              .fontSize(14)
              .fontColor($r('app.color.text_hint'))
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .justifyContent(FlexAlign.SpaceBetween)
          .onClick(() => {
            this.showClearCurrentConfirm()
          })

          Divider()

          // 清空所有记录
          Row() {
            Text('清空所有记录')
              .fontSize(16)
          }
          .width('100%')
          .height(56)
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            this.showClearAllConfirm()
          })
        }
        .width('100%')
        .backgroundColor($r('app.color.background_card'))
        .borderRadius(12)
        .margin({ left: 16, right: 16 })

        Blank()

        // 关于信息
        Column() {
          Text('CuTimer')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
          Text('版本 1.0.2')
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })
          Text('魔方计时器')
            .fontSize(14)
            .fontColor($r('app.color.text_hint'))
            .margin({ top: 2 })
        }
        .margin({ bottom: 90 })
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }

  // 清空当前类型记录确认
  private showClearCurrentConfirm() {
    let cancelBtn: AlertDialogButtonOptions = {
      value: '取消',
      action: (): void => {}
    }
    let confirmBtn: AlertDialogButtonOptions = {
      value: '确定',
      action: (): void => {
        storageHelper.clearRecords(this.currentCubeType)
      }
    }
    AlertDialog.show({
      title: '确认清空',
      message: `此操作不可撤销，确定要清空所有 ${this.currentCubeType} 的记录吗？`,
      primaryButton: cancelBtn,
      secondaryButton: confirmBtn
    } as AlertDialogParamWithButtons)
  }

  // 清空所有记录确认
  private showClearAllConfirm() {
    let cancelBtn: AlertDialogButtonOptions = {
      value: '取消',
      action: (): void => {}
    }
    let confirmBtn: AlertDialogButtonOptions = {
      value: '确定',
      action: (): void => {
        storageHelper.clearRecords()
      }
    }
    AlertDialog.show({
      title: '确认清空',
      message: '此操作不可撤销，确定要清空所有记录吗？',
      primaryButton: cancelBtn,
      secondaryButton: confirmBtn
    } as AlertDialogParamWithButtons)
  }
}
