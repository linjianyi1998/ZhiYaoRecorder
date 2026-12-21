# 知遥录音（ZhiYaoRecorder）

面向 **iOS 16.0+ / TrollStore（巨魔）免签直装** 的免费开源录音机。

- 作者署名：**知遥**
- GitHub：`linjianyi1998`
- 目标环境：iPhone 14 Pro / iOS 16.4.1 / TrollStore（无需开发者签名）
- 授权说明：**全部功能免费开放，无内购、无订阅、无收费锁、无广告**

## 核心功能

### 1. 录音主界面
- 按来源分类展示：**微信通话 / 来电录音 / 去电录音 / 语音备忘**
- 音频波形预览条（支持播放时高亮与点击拖动进度跳转）
- 相对时间、日期、格式（M4A / WAV / CAF）、时长、地点展示
- 搜索、按来源筛选、导入外部音频、系统分享、回收站
- 录音中底部实时声波控制条（暂停 / 继续 / 停止）

### 2. 全部免费设置模块（无收费锁）
1. **通话录音**：自动录音 / 接通时录音 / 快速录音 / 播放录音警告
2. **通知与提醒**：开始/结束提醒、触感反馈、通知横幅/角标/有声/详情、清除角标
3. **悬浮球**：可拖拽悬浮球、尺寸/透明度调节、声级计动画、长按开启实时字幕
4. **实时字幕（免费）**：基于 iOS Speech 框架，支持字体尺寸、行数、停留时长、样式切换及录音转文字
5. **应用程序**：自动录音/悬浮球/实时字幕联动、陌生号码与微信通话助理规则
6. **显示与外观**：柔和云雾 / 纯净素白 / 冰蓝极光背景、深浅模式、大图标与波形预览开关
7. **位置服务**：录音定位与逆地理编码记录
8. **内容共享**：导出元数据 JSON、**内置局域网 HTTP / WebDAV 服务器**（打开开关后直接用电脑浏览器访问下载录音）
9. **本地存储**：回收站、iCloud 备份选项、过期录音自动清理、支持「文件」App 直接共享
10. **网络存储**：WebDAV 服务提供商与连接配置
11. **后处理与输出**：真实切换 M4A / WAV / CAF 格式与音质（标准 / 高清 / 无损）
12. **自动化**：快捷指令 URL Scheme（`zhiyaorecorder://start`、`stop`、`toggle`）
13. **高级选项**：面容 ID 隐私锁、启动守护、右上角盾牌弹窗「妙手回春（SpringBoard 重启）/ 停止服务」

## 安装方式（TrollStore）

1. 打开本仓库的 **Releases** 或 **Actions** 页面，下载 `ZhiYaoRecorder_v1.0.0_TrollStore.ipa`
2. 分享到 iPhone 上用 **TrollStore** 打开并安装
3. 无需签名，永久有效

## 构建说明

仓库已配置 `.github/workflows/build-ipa.yml`，每次推送到 `main` 分支都会在 `macos-latest` 自动完成：
- 生成 1024×1024 蓝白声波图标
- `xcodegen generate` 生成 Xcode 工程
- `xcodebuild` 编译 arm64 Release（免签名）
- `ldid -S` 注入 `ZhiYaoRecorder.entitlements`
- 打包并发布 `ZhiYaoRecorder_v1.0.0_TrollStore.ipa`

> **技术提示**：iOS 非越狱环境下系统限制普通 App 直接静默截取蜂窝电话下行音轨；本应用提供完整的麦克风/外放录音、实时字幕、波形播放、WebDAV 导出与 TrollStore 免签 entitlements，所有录音与字幕数据均保存在本机 `Documents/ZhiYaoRecordings`。

---
「知遥」倾情献制 · GitHub: [linjianyi1998](https://github.com/linjianyi1998)
