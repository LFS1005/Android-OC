<p align="center">
  <img src="docs/launch_splash_landscape.gif" width="600" alt="OpenCode">
</p>

# Android-OC

Android-OC 是一款掌上 Agent 工具。

基于 OpenCode 作为 Agent 本体基座，重新开发并深度适配手机等便携设备的完整工具。围绕触屏交互、移动网络、后台保活和便携场景重新设计，让完整的 Agent 工作流装进口袋。

本项目的核心 opencode-cli：https://github.com/anomalyco/opencode/

特别鸣谢：DSH-GO：https://github.com/ccch1mneyyy/dsh-go/ <sub>（参考部分实现）</sub>

## 实机演示

### 对话内

<table width="100%">
  <tr>
    <td width="33%" align="center">
      <a href="docs/screenshots/25-40-50.jpg"><img src="docs/screenshots/25-40-50.jpg" width="100%" alt="正常会话"></a><br>
      <sub>正常会话</sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/screenshots/26-09-00.jpg"><img src="docs/screenshots/26-09-00.jpg" width="100%" alt="新建会话"></a><br>
      <sub>新建会话</sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/screenshots/26-19-20.jpg"><img src="docs/screenshots/26-19-20.jpg" width="100%" alt="模型选择"></a><br>
      <sub>模型选择</sub>
    </td>
  </tr>
</table>

## 功能对比

如果您需要功能全面、all in one 的移动设备 AI 体验，例如多 Agent 切换、多端协同、插件市场与 MCP、手机自动化、语音通话、Live2D/3D 陪伴、Tavern、自动更新等，您可以选择 DSH-GO。

如果您要求纯粹的 OpenCode 体验，专为移动设备定制的原生 UI、开箱即用的本机 Ubuntu 容器、交互式终端和后台保活，选择 **Android-OC**。

图例：● 支持　— 无 / 未内置

| 能力 | opencode-cli | Android-OC（本项目） | DSH-GO |
| --- | :---: | :---: | :---: |
| 移动端 GUI | — | ● | ● |
| 手机端一键部署 | — | ● | ● |
| 本机运行环境 | 依赖宿主环境 | proot Ubuntu 24.04 | 多平台运行时 |
| OpenCode 接入 | ● | ● | ● |
| Agent 数量 | 1 | 1 | 10+ |
| 多设备协同 | — | 远程连接 | SSH / Remote / Agent Hive |
| 交互式终端 | 系统终端 | xterm + PTY | 多终端 |
| 后台保活 | — | ● | ● |
| 消息界面 | 纯文本 | 玻璃 UI / 卡片 / 背景模糊 | 原生 UI / Web UI / 卡片 |
| 插件与 MCP | — | — | ● |
| 手机自动化 | — | — | ● |
| 语音与通话 | — | — | ● |
| 陪伴与娱乐 | — | — | ● |
| 分享与 Tavern | — | — | ● |
| 自动更新 | — | — | ● |
| 部署方式 | 命令行 + 自配环境 | 单一 APK | 多端多模块 |

一句话总结：opencode-cli 只有命令行，手机使用需自行配置环境；DSH-GO 覆盖多 Agent、多端、插件、MCP、手机控制、Live2D/3D、Tavern、自动更新等模块；Android-OC 聚焦 OpenCode 掌上工作流。

### 手机配置与运行体验

图例：X 无法运行　卡顿　较卡顿　流畅　很流畅

| 手机配置 | opencode+完整LinuxVM | Android-OC（本项目） | DSH-GO |
| --- | :---: | :---: | :---: |
| 低配：≤4GB RAM / Android 8 以下 / 非 arm64 / 可用存储 <2GB | X | X | X |
| 入门：4–6GB RAM / Android 8–10 / 老款 arm64 | 卡顿 | 较卡顿 | 卡顿 |
| 主流：6–8GB RAM / Android 11+ / 现代 arm64 | 较卡顿 | 流畅 | 较卡顿 |
| 高配：8–12GB+ RAM / Android 12+ / 新 arm64 | 流畅 | 很流畅 | 流畅 |

opencode+完整LinuxVM 需自行配置 Termux、Linux 容器或虚拟机；未配置环境时按 X 计。

## 主题与设置

<table width="100%">
  <tr>
    <td width="33%" align="center">
      <a href="docs/screenshots/25-48-03.jpg"><img src="docs/screenshots/25-48-03.jpg" width="100%" alt="设置面板"></a><br>
      <sub>设置面板</sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/screenshots/28-39-71.jpg"><img src="docs/screenshots/28-39-71.jpg" width="100%" alt="主题色"></a><br>
      <sub>主题色</sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/screenshots/28-42-49.jpg"><img src="docs/screenshots/28-42-49.jpg" width="100%" alt="触感与玻璃"></a><br>
      <sub>触感与玻璃</sub>
    </td>
  </tr>
  <tr>
    <td width="33%" align="center">
      <a href="docs/screenshots/29-39-24.jpg"><img src="docs/screenshots/29-39-24.jpg" width="100%" alt="自定义背景与模糊"></a><br>
      <sub>自定义背景与模糊</sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/screenshots/29-48-09.jpg"><img src="docs/screenshots/29-48-09.jpg" width="100%" alt="会话列表"></a><br>
      <sub>会话列表</sub>
    </td>
    <td width="33%"></td>
  </tr>
</table>
