<p align="center">
  <img src="docs/images/hero.png" alt="Axilane" width="900">
</p>

# Axilane

Axilane 是一款面向极核（Zeeho）电动车的 iOS 应用，整合了车辆状态、设备管理、仪表投屏、CarPlay，以及带街景路线的 3D 骑行记录回放。

- 支持 iOS 17 及以上，仅支持 iPhone。
- 工程与 Scheme 名称均为 `Axilane`，Widget 扩展为 `AxilaneWidget`。
- 手机界面采用 Color Bento 视觉风格；车辆与设备页面沿用 jihe-drive-ios 的信息结构；仪表与主题页面参考 NinebotDash。
- 3D 骑行回放同时展示立体车模与按速度着色的轨迹，车模来自随包内置的极核官方模型。

![内置 3D 车模](docs/images/models.png)

## 功能

### 车辆
- 展示车辆名称、电量、续航、在线状态、里程与胎压等信息。
- 首页主视觉可显示 3D 车模，支持拖动旋转查看。
- 点击车辆名称可打开「车辆外观」面板，切换内置 3D 车模或 2D 车图。
- 车辆外观选择会同步用于骑行记录的 3D 回放。
- 坐垫联动、灯光开关、车辆设置等入口沿用原有业务流程。

### 设备
- 扫描并管理蓝牙设备：控制器、保护板、电量表、灯具等。
- 控制器卡片直接打开完整设置，可配置品牌协议、连接、实时数据、延迟补偿、投屏自动连接、目标设备和测速校准。
- 已连接的控制器会被记忆，重启后自动恢复连接。
- 保护板与电量表作为电池数据来源，控制器作为独立模块参与数据展示。

### 仪表与投屏
- 仪表页包含「仪表 / 主题」切换。
- 主题页支持本机预览、收藏、信息查看与模拟 riding 开关。
- CarPlay / 投屏入口位于「车辆与导航」分组。
- 投屏会读取车辆与电池的实时数据，并与 CarPlay 会话互斥管理。

### 骑行记录
- 骑行列表展示里程、时长、速度与轨迹。
- 进入单条记录后默认展示 3D 追车视角。
- 3D 模式使用真实车模，并在 MapKit 街景底图上绘制按速度着色的轨迹：
  - 蓝色 → 青色 → 绿色 → 黄色 → 红色，表示由慢到快。
- 回放支持播放、暂停、倍速、时间轴拖动、全览 / 跟车切换、夜景 / 日间底图切换。
- 暂停时仍保持近景追车视角；需要查看整段路线时，点击顶栏的「全览」按钮。
- 路线窗口与车模逐帧同步，解决车模跑在路线前面的问题。

### 内置 3D 车模
以下车模随 App 一起分发，无需联网下载，切换即时生效：

| 车型 | 说明 |
|---|---|
| AE8 | 银白 |
| AE6 Pro | ZH4000DT-2A，银灰 |
| AE4 MAX2+ | ZH3500DT-2A，银灰 |
| AE4 MAX2+ | ZH3500DT-2，曜石黑 |
| AE4 MAX2+ | ZH3500DT-2，深空灰 |
| AE3 Pro | ZH1300DT-6，白色 |
| AE2 Pro | ZH1600DT-4，银灰 |

车模文件位于 `Axilane/Resources/OfflineVehicleModels/models/pic3d/`，清单为同目录的 `pic3d.json`。
这些资源来自极核官方 App 车模库转存，仅在 App 内用于车辆展示与骑行回放。

## 快速开始

### 环境要求
- macOS 14 或更高版本
- Xcode 15 或更高版本（完整运行时需要支持 Swift 6 toolchain 的 Xcode）
- iOS 17 或以上真机 / 模拟器

### 构建完整运行时
本项目不是普通的 XcodeGen 壳工程。完整的 Axilane 运行时需要由固定版本的 NinebotDash 上游代码生成：

```bash
git clone https://github.com/lswlc33/zeeho-3d-models.git /tmp/zeeho-3d-models
git clone https://github.com/zyfzsi/NinebotDash.git /tmp/NinebotDash
cd /tmp/NinebotDash
git checkout "$(python3 -c 'import json;print(json.load(open("/Users/hanlin/Developer/XcodeProjects/Axilane/AxilaneIntegration/FullRuntimeLock.json"))["commit"])')"

cd /Users/hanlin/Developer/XcodeProjects/Axilane
python3 AxilaneIntegration/prepare_full_runtime.py \
  --upstream /tmp/NinebotDash \
  --acknowledge-private-evaluation
```

本机校验命令：

```bash
bash AxilaneIntegration/validate_full_runtime.sh --acknowledge-private-evaluation
bash AxilaneIntegration/run_portable_contracts.sh
python3 AxilaneIntegration/verify_product_identity.py
python3 AxilaneIntegration/audit_product_brand.py
```

> 说明：普通 `xcodegen generate` 生成的是回归壳工程，`MainTabView` 有编译期保护，不能作为交付应用。

### 云端构建与发布
发布由 GitHub Actions 完成，推荐直接触发工作流：

```bash
gh workflow run 'Axilane cloud iOS release candidate' \
  --repo oooooohmygad/Axilane \
  --ref main
```

工作流会：
1. 校验产品身份、品牌审计与可移植契约。
2. 拉取固定版本上游并生成完整运行时。
3. 使用仓库现有的 3 个 MFi Secrets 做身份配对自检。
4. 将 `certificate.p7b`、`leaf.cer`、`private.x963` 注入 App Bundle。
5. 编译 Release 配置设备包，校验 App / Widget 身份与内置资源。
6. 发布未签名 IPA、`SHA256SUMS.txt`、上游 LICENSE 和 NOTICE。

macOS runner 繁忙时，工作流可能在排队 15 分钟后被取消；重新触发即可，这不是代码错误。

## 版本与发布

版本号为三段式 `x.y.z`，构建号单调递增。发布信息在 `Sync/upstreams.json` 的 `identity.release_candidate` 段维护，包含版本、构建号、Tag、IPA 名称、更新说明和构建元数据。

Release 资产命名固定，不允许添加额外后缀：

```text
Axilane-<version>.ipa
Axilane-Android-<version>.apk
SHA256SUMS.txt
NinebotDash-LICENSE.txt
NinebotDash-NOTICE.txt
```

已发布的版本不会被覆盖；需要改动时必须递增版本。

## 目录结构

```text
Axilane/
  Features/
    Vehicle/           # 车辆首页、3D 车模选择、离线资源
    Ride/              # 骑行记录、轨迹回放、街景路线
    Device/            # 蓝牙设备、控制器、保护板
    Dashboard/         # 仪表与主题
    Mirror/            # 投屏与 CarPlay
  Core/                # 网络、模型、工具、缓存
  Resources/
    MeterStyles/       # 仪表主题素材
    OfflineVehicleModels/  # 随包 3D 车模与清单
AxilaneWidget/         # Widget 扩展
AxilaneIntegration/    # 运行时生成、校验、发布脚本
Sync/                  # 上游版本锁与产品配置
docs/images/           # README 配图
```

## 数据来源与署名

- 车辆、设备与骑行数据来自用户授权接入的极核 / 九号服务体系。
- 仪表运行时基于 NinebotDash 固定版本，原作者 Fancy（zyfzsi）：<https://github.com/zyfzsi/NinebotDash>
- 3D 车模来自极核官方 App 资源转存仓库：<https://github.com/lswlc33/zeeho-3d-models>
- 上游 LICENSE 与 NOTICE 随每次 Release 一起分发。
- 第三方主题署名与素材使用限制以各资源内声明为准。

Axilane 不是 NinebotDash 或极核官方发布版本，它是面向个人使用与自签名分发的非官方集成项目。

## 安全与隐私

- 仓库 Secrets 名称记录在配置中，值从不写入源码或日志。
- MFi 身份文件仅在云端构建时由 Secrets 注入，构建结束后清理临时文件。
- 当前公开 Release 的 IPA 包含 MFi 认证材料；任何下载者均可提取，请自行评估风险。
- 请仅从项目官方 Release 下载安装包，并对未知来源的包保持谨慎。

## 相关文档

- [集成说明](AxilaneIntegration/README.md)
- [同步与上游维护](Sync/README.md)
- [项目规则](AGENTS.md)
- [免责声明](DISCLAIMER.md)
