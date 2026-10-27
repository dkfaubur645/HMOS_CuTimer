import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { storageHelper } from '../utils/storage'
import { initWindowStage } from '../utils/windowHelper'
import { smartCubeManager } from '../bluetooth/SmartCubeManager'

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    smartCubeManager.disconnect()
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    // 缓存 WindowStage，供组件控制屏幕常亮
    initWindowStage(windowStage);
    smartCubeManager.init()

    try {
      storageHelper.init(this.context)
    } catch (e) {
      hilog.error(DOMAIN, 'testTag', 'StorageHelper init failed: %{public}s', (e as Error).message)
    }

    // 设置沉浸式全屏布局
    this.setupImmersiveLayout(windowStage);

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  private async setupImmersiveLayout(windowStage: window.WindowStage): Promise<void> {
    try {
      const mainWindow = await windowStage.getMainWindow();
      // 1. 设置窗口全屏（沉浸式布局，不避让状态栏与导航条）
      await mainWindow.setWindowLayoutFullScreen(true);
      hilog.info(DOMAIN, 'testTag', 'Succeeded in setting the window layout to full-screen mode.');

      // 2. 根据当前颜色模式设置状态栏内容颜色，避免深色模式下状态栏图标不可见
      const colorMode = this.context.config.colorMode;
      const contentColor = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ? '#FFFFFF' : '#000000';
      await mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: contentColor
      });

      // 3. 获取状态栏避让区域
      const systemArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const topHeight = px2vp(systemArea.topRect.height);
      AppStorage.setOrCreate<number>('topRectHeight', topHeight);

      // 4. 获取底部导航条避让区域
      const navArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const bottomHeight = px2vp(navArea.bottomRect.height);
      AppStorage.setOrCreate<number>('bottomRectHeight', bottomHeight);

      // 5. 监听避让区域变化（如折叠屏展开、旋转等）
      mainWindow.on('avoidAreaChange', (data) => {
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
          AppStorage.set<number>('topRectHeight', px2vp(data.area.topRect.height));
        } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
          AppStorage.set<number>('bottomRectHeight', px2vp(data.area.bottomRect.height));
        }
      });
    } catch (err) {
      const error = err as BusinessError;
      hilog.error(DOMAIN, 'testTag', 'Failed to setup immersive layout: %{public}s', JSON.stringify(error));
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    smartCubeManager.onBackground()
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    hilog.info(DOMAIN, 'testTag', 'onConfigurationUpdate, colorMode: %{public}d', newConfig.colorMode);
    const contentColor = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ? '#FFFFFF' : '#000000';
    window.getLastWindow(this.context).then((mainWindow) => {
      mainWindow.setWindowSystemBarProperties({
        statusBarContentColor: contentColor
      });
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'Failed to update statusBarContentColor: %{public}s', JSON.stringify(err));
    });
  }
}
