import { SymbolGlyphModifier } from '@kit.ArkUI'
import { hdsMaterial, HdsTabs, HdsTabsController } from '@kit.UIDesignKit'
import TimerPage from '../components/TimerPage'
import RecordsPage from '../components/RecordsPage'
import MorePage from '../components/MorePage'
import { CubeType } from '../models/types'
import { storageHelper } from '../utils/storage'

interface TabMenuItem {
  normalIcon: SymbolGlyphModifier
  selectedIcon: SymbolGlyphModifier
  label: string
}

@Entry
@Component
struct Index {
  @State currentIndex: number = 0  // 默认选中"计时"（第1个标签）
  @State currentCubeType: CubeType = CubeType.THREE  // 默认3x3
  @State isTimerRunning: boolean = false
  @State materialType: hdsMaterial.MaterialType = hdsMaterial.MaterialType.ADAPTIVE
  @State materialLevel: hdsMaterial.MaterialLevel = hdsMaterial.MaterialLevel.ADAPTIVE
  @StorageProp('topRectHeight') topRectHeight: number = 0
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0
  @StorageProp('appliedScrambleCounter') @Watch('onAppliedScrambleChanged') appliedScrambleCounter: number = 0
  private isProgrammaticTabChange: boolean = false
  private hdsTabsController: HdsTabsController = new HdsTabsController()
  private tabMenuItems: TabMenuItem[] = [
    {
      normalIcon: new SymbolGlyphModifier($r('sys.symbol.exposure')),
        //.fontColor($r('sys.color.ohos_id_color_bottom_tab_icon_off')),
      selectedIcon: new SymbolGlyphModifier($r('sys.symbol.exposure')),
        //.fontColor($r('app.color.tab_selected')),
      label: '计时'
    },
    {
      normalIcon: new SymbolGlyphModifier($r('sys.symbol.dot_video')),
        //.fontColor($r('sys.color.ohos_id_color_bottom_tab_icon_off')),
      selectedIcon: new SymbolGlyphModifier($r('sys.symbol.dot_video')),
        //.fontColor($r('app.color.tab_selected')),
      label: '记录'
    },
    {
      normalIcon: new SymbolGlyphModifier($r('sys.symbol.ellipsis_bubble')),
       // .fontColor($r('sys.color.ohos_id_color_bottom_tab_icon_off')),
      selectedIcon: new SymbolGlyphModifier($r('sys.symbol.ellipsis_bubble')),
       // .fontColor($r('app.color.tab_selected')),
      label: '更多'
    }
  ]

  aboutToAppear() {
    // 初始化 AppStorage 刷新计数器
    AppStorage.setOrCreate<number>('recordsRefreshCounter', 0)
    // 初始化观察功能开关
    AppStorage.setOrCreate<boolean>('observationEnabled', storageHelper.getObservationEnabled())
    // 初始化打乱公式显示开关
    AppStorage.setOrCreate<boolean>('showScramble', storageHelper.getShowScramble())
    // 初始化打乱公式显示记法
    AppStorage.setOrCreate<string>('scrambleNotation', storageHelper.getScrambleNotation())
    // 初始化惩罚弹窗开关
    AppStorage.setOrCreate<boolean>('showPenaltyDialog', storageHelper.getShowPenaltyDialog())
    // 初始化惩罚弹窗时间显示
    AppStorage.setOrCreate<string>('penaltyTimeDisplay', '')
    // 初始化应用打乱公式计数器（用于记录页→计时页传递打乱公式）
    AppStorage.setOrCreate<number>('appliedScrambleCounter', 0)
    AppStorage.setOrCreate<string>('appliedScramble', '')
    // 从 storageHelper 加载上次选择的魔方类型
    this.currentCubeType = storageHelper.getCurrentCubeType()
    AppStorage.setOrCreate<boolean>('smartCubeAutoTiming', storageHelper.getSmartCubeAutoTiming())
    AppStorage.setOrCreate<boolean>('smartCubeFollowGyro', storageHelper.getSmartCubeFollowGyro())
    // 查询设备支持的沉浸光感材质能力，自动降级
    const supportedTypes: Array<hdsMaterial.MaterialType> = hdsMaterial.getSystemMaterialTypes()
    if (supportedTypes.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0) {
      this.materialType = hdsMaterial.MaterialType.IMMERSIVE
      this.materialLevel = hdsMaterial.MaterialLevel.ADAPTIVE
    }
  }

  /**
   * 当从记录页应用打乱公式时，自动切换到计时Tab
   */
  private onAppliedScrambleChanged(): void {
    if (this.appliedScrambleCounter > 0 && this.currentIndex !== 0) {
      this.isProgrammaticTabChange = true
      this.hdsTabsController.changeIndex(0)
      this.currentIndex = 0
    }
  }

  build() {
    Column() {
      HdsTabs({ controller: this.hdsTabsController }) {
        TabContent() {
          TimerPage({
            currentCubeType: $currentCubeType,
            isTimerRunning: $isTimerRunning,
            isActive: this.currentIndex === 0,
            onRecordAdded: () => {
              const c = AppStorage.get<number>('recordsRefreshCounter') ?? 0
              AppStorage.set<number>('recordsRefreshCounter', c + 1)
            }
          })
        }
        .tabBar(new BottomTabBarStyle({
          normal: this.tabMenuItems[0].normalIcon,
          selected: this.tabMenuItems[0].selectedIcon
        }, this.tabMenuItems[0].label).labelStyle({ selectedColor: $r('app.color.tab_selected') }))

        TabContent() {
          RecordsPage({ currentCubeType: $currentCubeType })
        }
        .tabBar(new BottomTabBarStyle({
          normal: this.tabMenuItems[1].normalIcon,
          selected: this.tabMenuItems[1].selectedIcon
        }, this.tabMenuItems[1].label).labelStyle({ selectedColor: $r('app.color.tab_selected') }))

        TabContent() {
          MorePage({ currentCubeType: $currentCubeType })
        }
        .tabBar(new BottomTabBarStyle({
          normal: this.tabMenuItems[2].normalIcon,
          selected: this.tabMenuItems[2].selectedIcon
        }, this.tabMenuItems[2].label).labelStyle({ selectedColor: $r('app.color.tab_selected') }))
      }
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .barMode(BarMode.Fixed)
      .scrollable(false)
      .barFloatingStyle({
        barBottomMargin: 28,
        systemMaterialEffect: {
          materialType: this.materialType,
          materialLevel: this.materialLevel
        }
      })
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barBackgroundStyle({
        maskColor: $r('app.color.page_background'),
        maskHeight: 80
      })
      .onChange((index: number) => {
        if (this.isProgrammaticTabChange) {
          this.isProgrammaticTabChange = false
          return
        }
        if (this.isTimerRunning) {
          this.hdsTabsController.changeIndex(0)
          return
        }
        this.currentIndex = index
        const c = AppStorage.get<number>('recordsRefreshCounter') ?? 0
        AppStorage.set<number>('recordsRefreshCounter', c + 1)
      })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topRectHeight })
    .backgroundColor($r('app.color.page_background'))
  }
}
