# 水果忍者（tvOS）

<!-- 改动记录：2026-12-18 新建；同日补音效与静音说明；同日补首次进入校准指引说明 -->

SwiftUI + SpriteKit，tvOS 17+。水果从底部抛物线飞起，划刀切中得分，
漏掉扣命，切到炸弹扣 50 分并扣 1 命，3 命用完游戏结束。0.45 秒内连续
切中累连击，3 连起每刀额外加连击数分。

## 操作方式

两种刀法可混用，共用同一套切判定（刀光线段与水果圆相交，且刀速
≥900 px/s，慢慢蹭不算切）：

1. **挥动 Siri 遥控器**（主玩法）：GameController `GCMotion` 读遥控器
   姿态角 roll/pitch，相对校准中心映射成屏幕上的虚拟刀尖，挥动即划出
   刀光。角速度太小（<0.9 rad/s）视为静止不产生刀光。
   - 按 **Select** 以当前姿态重新校准中心（刀尖漂移时用）；
   - 首次收到体感数据自动以当时姿态为中心。
   - **首次进入校准指引**：全屏四步（指向屏幕中心 → 按 Select 校准 →
     左右挥动试刀，虚拟刀尖光点实时跟随、挥幅够大自动打勾 → 完成）。
     菜单键或「跳过」可退出；完成/跳过后不再自动出现，之后点 HUD
     「🎯 校准」或游戏结束页「重新校准」可重进（指引期间游戏暂停）。
2. **触控板滑动**：在遥控器触控板上滑动，间接触摸点映射到场景坐标划刀。
   无体感信号时也能玩。

## 音效

全部由 `AVAudioEngine` **程序合成波形**，不依赖任何音频文件，无版权问题：

| 事件 | 合成方式 |
|---|---|
| 挥刀 whoosh | 带通噪声扫频，140ms 限流 |
| 切水果 splat | 噪声爆裂 + 音高下滑 |
| 炸弹爆炸 | 低通噪声 + 52Hz 低频衰减 |
| 漏掉 | 440→196Hz 下行提示音 |
| 连击（≥3） | 五声音阶上行琶音，连击越高音越高 |
| 游戏结束 | 三音下行 |

静音开关：遥控器**播放/暂停键**，或界面右上角「🔊 音效 / 🔇 静音」按钮；
状态存 UserDefaults，下次启动保持。菜单键是 tvOS 系统返回/退出行为，不占用。

## 工程结构

```
project.yml                     XcodeGen 工程描述（tvOS 17）
.github/workflows/build.yml     GitHub Actions macOS 未签名编译
FruitNinja/
  App/FruitNinjaApp.swift       入口
  Models/FruitKind.swift        水果/炸弹种类（emoji+底色+分值）
  Game/GameScene.swift          抛射/刀光/切判定/连击/扣命
  Game/FruitNode.swift          水果节点、切两半动画
  Game/GameState.swift          分数/命/连击（HUD 状态）
  Game/SoundEngine.swift        合成音效引擎
  Input/RemoteMotionController.swift  遥控器体感输入
  Views/ContentView.swift       SpriteKit 场景 + HUD + 静音按钮
```

本地生成工程（需 Mac + XcodeGen）：

```bash
brew install xcodegen
xcodegen generate
open FruitNinja.xcodeproj
```

## 云端编译（GitHub Actions）

推到 GitHub 后，`.github/workflows/build.yml` 自动在 macOS runner 上
装 XcodeGen 生成工程，并做 tvOS 模拟器未签名编译验证
（`CODE_SIGNING_ALLOWED=NO`）。公开仓库的 macOS runner 免费；
未签名包只能验证编译，**不能装真机**。

## 上 TestFlight 装到 Apple TV

1. **改 Bundle ID**：`project.yml` 里现在是占位
   `com.example.fruitninja`，改成你开发者账号名下的 ID
   （如 `com.<你的标识>.fruitninja`）。
2. 在 App Store Connect 用该 Bundle ID 新建 tvOS App 记录。
3. 签名打包二选一：
   - **Xcode Cloud**：开发者计划每月含 25 计算小时。首次配置工作流
     需要一台 Mac 上的 Xcode 连一次仓库，之后推送自动编译并上传
     TestFlight。
   - **GitHub Actions 签名打包**：把开发者证书（.p12）和描述文件放
     仓库 Secrets，workflow 里导入后 `xcodebuild archive` +
     `-exportArchive` 上传。当前 workflow 只做未签名验证，签名步骤
     需另加。
4. Apple TV 上装 TestFlight，登录开发者账号（或用邀请码兑换），
   安装本 App 即可游玩。2022 款 Apple TV 4K（A15）可跑最新 tvOS，
   本工程最低 tvOS 17 没问题。

## 已知待办

- App 图标（tvOS Brand Assets）未做，上 TestFlight 前需补；
- 体感映射符号（pitch 方向）与灵敏度（`angleRange`、角速度阈值）
  需真机实测后微调，参数都在 `RemoteMotionController.swift` 顶部；
- 音效为合成波形，音色偏电子，真机听感后可再调参数。
