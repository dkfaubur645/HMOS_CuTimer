# HMOS_CuTimer

A timer for cuber on HarmonyOS.

鸿蒙原生魔方计时器，支持手机、平板及二合一设备。

## 功能

- 多种魔方打乱公式、手动计时、观察倒计时、成绩与平均成绩统计。
- GAN 智能魔方原生蓝牙连接、实时 3D 状态、陀螺仪姿态跟随及状态重置。
- 逐步检测三阶打乱公式，打乱完成后下一转自动开始计时，复原后保存成绩。
- 还原步骤和时间记录，支持单步与自动 3D 回放、复制带时间的步骤表。
- API 26 沉浸光感，保留 API 23 兼容处理。

智能魔方协议、使用方法及尚待真机验证的范围见 [智能魔方文档](docs/smart-cubes.md)。

## 开发与构建

1. 使用包含 HarmonyOS SDK 26.0.0 的 DevEco Studio 打开项目。
2. 同步 OhPM 依赖；本机 SDK 路径由 IDE 生成，不提交 `local.properties`。
3. 如需安装或签名发布，在 DevEco Studio 中配置自己的签名证书。仓库不包含个人签名配置及证书。
4. 构建 HAP 使用 `assembleHap`；构建 APP 使用项目级 `assembleApp`。

编译与目标版本为 26.0.0，最低兼容版本为 6.1.0(23)。

## 核心逻辑测试

使用 Node.js 运行：

```text
node tests/smart-cube.test.cjs <typescript.js 的绝对路径>
```

可以使用 DevEco Studio 随 Hvigor 提供的 TypeScript 编译器。测试模拟平台 API，不替代真实蓝牙连接与设备界面验证。

## 第三方声明

GAN 协议、加密和姿态处理参考的开源项目及其 MIT 许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
