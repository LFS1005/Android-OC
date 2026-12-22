<div align="center">

<img src="docs/readme/hero.jpg" width="100%" alt="Android-OC">

<b>简体中文</b> · <a href="README.en.md">English</a>

**装进口袋的 AI 编程 Agent · OpenCode + 本机 Ubuntu + 液态玻璃 UI**

<a href="https://github.com/LFS1005/Android-OC/releases"><img src="https://img.shields.io/github/v/tag/LFS1005/Android-OC?style=flat-square&labelColor=1B1C23&color=4DA3FF&label=version" alt="version"></a>
<a href="https://github.com/LFS1005/Android-OC/stargazers"><img src="https://img.shields.io/github/stars/LFS1005/Android-OC?style=flat-square&labelColor=1B1C23&color=FFD60A" alt="stars"></a>
<img src="https://img.shields.io/badge/Android-8.0%2B-30D158?style=flat-square&labelColor=1B1C23&logo=android&logoColor=white" alt="Android">
<img src="https://img.shields.io/badge/Flutter-Dart_3.12%2B-64D2FF?style=flat-square&labelColor=1B1C23&logo=flutter&logoColor=white" alt="Flutter">
<img src="https://img.shields.io/badge/OpenCode-1.19.6-BF5AF2?style=flat-square&labelColor=1B1C23" alt="OpenCode">
<img src="https://img.shields.io/badge/Ubuntu-24.04-FF9F0A?style=flat-square&labelColor=1B1C23&logo=ubuntu&logoColor=white" alt="Ubuntu">

<a href="#features">功能</a> · <a href="#start">快速开始</a> · <a href="#arch">架构</a> · <a href="#compare">对比</a> · <a href="#faq">常见问题</a>

</div>

---

**Android-OC** 是一款掌上 Agent 工具：以 [OpenCode](https://github.com/anomalyco/opencode) 作为 Agent 本体，围绕触屏交互、移动网络、后台保活和便携场景重新设计。无需 Termux 或虚拟机，一个 APK 即可在手机上读代码、改代码、跑命令。

<a id="features"></a>

## ✨ 功能亮点

<table>
<tr>
<td width="34%" align="center"><img src="docs/screenshots/25-40-50.jpg" width="260" alt="Agent 工作流"></td>
<td width="66%" valign="middle">

### 看得清每一步

- 思考、读取、编辑、运行分步展示，可展开查看
- 编辑步骤直接标出增删行数
- 实时显示输出速度和上下文用量
- 权限请求与提问以卡片形式处理

</td>
</tr>
</table>

<table>
<tr>
<td width="66%" valign="middle">

### 为触屏设计

- 常用任务一键开始
- 支持拍照和图片输入
- 支持斜杠命令、随时停止
- 从任意消息分叉或回退，长对话可压缩

</td>
<td width="34%" align="center"><img src="docs/screenshots/26-09-00.jpg" width="260" alt="新建会话"></td>
</tr>
</table>

<table>
<tr>
<td width="34%" align="center"><img src="docs/screenshots/26-19-20.jpg" width="260" alt="模型选择"></td>
<td width="66%" valign="middle">

### 模型自由

- 会话内随时切换模型
- 标注思考、识图能力和上下文长度
- 可添加自定义服务商并拉取模型列表

</td>
</tr>
</table>

<table>
<tr>
<td width="66%" valign="middle">

### 随身工作台

- 会话按日期整理，支持按标题或目录搜索
- 内置 xterm 终端，直达容器 bash
- 前台服务保活，附带各厂商后台权限引导

</td>
<td width="34%" align="center"><img src="docs/screenshots/29-48-09.jpg" width="260" alt="会话列表"></td>
</tr>
</table>

> 🔌 不想在手机上跑？也可以连接**远程 OpenCode 服务**。

<a id="themes"></a>

## 🎨 个性化

主题色、背景图与模糊、玻璃透明度、高光亮度、触感反馈，都可以调。

<table>
<tr>
<td width="25%" align="center"><img src="docs/screenshots/25-48-03.jpg" alt="深海蓝"><br><sub>深海蓝</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/28-39-71.jpg" alt="翠绿"><br><sub>翠绿</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/28-42-49.jpg" alt="赤红"><br><sub>赤红</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/29-39-24.jpg" alt="自定义背景"><br><sub>自定义背景</sub></td>
</tr>
</table>

<a id="start"></a>

## 🚀 快速开始

**运行要求**：arm64 设备，Android 8.0+；建议 6GB 以上内存、2GB 以上可用存储。

### 安装使用

1. 在 [Releases](https://github.com/LFS1005/Android-OC/releases) 获取 APK 并安装
2. 选择本机 Ubuntu 容器（首次解压约 1–3 分钟），或填写远程服务地址
3. 按引导开启通知与电池优化豁免
4. 选择模型，开始对话

### 从源码构建

需要 Flutter（Dart 3.12+）、Android SDK、Python 3 和 `dpkg-deb`。rootfs 不在仓库中，需先用脚本生成。

```bash
git clone https://github.com/LFS1005/Android-OC.git
cd Android-OC
python3 tooling/build_rootfs.py
flutter pub get
flutter build apk --release --target-platform android-arm64
```

<a id="arch"></a>

## 🧩 架构

```mermaid
flowchart LR
    UI["Flutter UI<br/>原生界面"] -->|HTTP / SSE| S["opencode serve<br/>127.0.0.1:4097"]
    UI -->|PTY| B["bash"]
    subgraph C["proot · Ubuntu 24.04"]
        S
        B
    end
    K["前台保活服务"] -.-> C
    UI -.->|远程模式| R["远程 OpenCode"]
```

```text
lib/
├── api/       # OpenCode HTTP API
├── state/     # Riverpod
├── ui/        # pages & widgets
├── runtime/   # PTY / Android bridge
├── theme/     # Liquid Glass
└── feel/      # haptics
android/       # Kotlin: proot runtime, keep-alive service
tooling/       # rootfs & splash scripts
```

<a id="compare"></a>

## ⚖️ 功能对比

要**纯粹的 OpenCode 体验**，选 Android-OC；要多 Agent、插件、MCP、手机自动化等 all in one 体验，选 [DSH-GO](https://github.com/ccch1mneyyy/dsh-go)。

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

<details>
<summary><b>不同手机配置下的运行体验</b></summary>

<br>

图例：X 无法运行　卡顿　较卡顿　流畅　很流畅

| 手机配置 | opencode+完整LinuxVM | Android-OC（本项目） | DSH-GO |
| --- | :---: | :---: | :---: |
| 低配：≤4GB RAM / Android 8 以下 / 非 arm64 / 可用存储 <2GB | X | X | X |
| 入门：4–6GB RAM / Android 8–10 / 老款 arm64 | 卡顿 | 较卡顿 | 卡顿 |
| 主流：6–8GB RAM / Android 11+ / 现代 arm64 | 较卡顿 | 流畅 | 较卡顿 |
| 高配：8–12GB+ RAM / Android 12+ / 新 arm64 | 流畅 | 很流畅 | 流畅 |

opencode+完整LinuxVM 需自行配置 Termux、Linux 容器或虚拟机；未配置环境时按 X 计。

</details>

<a id="faq"></a>

## ❓ 常见问题

<details>
<summary><b>需要 root 吗？</b></summary>

不需要。Ubuntu 环境通过 proot 在用户态运行。

</details>

<details>
<summary><b>支持 32 位或 x86 设备吗？</b></summary>

不支持，目前只构建 `arm64-v8a`。

</details>

<details>
<summary><b>哪些操作需要联网？</b></summary>

调用云端模型和下载依赖需要联网。

</details>

<details>
<summary><b>切到后台后任务中断了怎么办？</b></summary>

在权限引导页开启通知、忽略电池优化，以及厂商的自启动和后台运行权限。

</details>

<details>
<summary><b>远程连接安全吗？</b></summary>

请优先使用 HTTPS 或 VPN，并为服务设置密码。应用允许明文 HTTP，不要在公共网络上直接暴露服务。

</details>

<a id="contributing"></a>

## 🤝 参与贡献

欢迎提交 [Issue](https://github.com/LFS1005/Android-OC/issues) 和 [Pull Request](https://github.com/LFS1005/Android-OC/pulls)。反馈问题时请附上机型、Android 版本和复现步骤。

## 🙏 致谢

- [OpenCode](https://github.com/anomalyco/opencode)：本项目的核心 Agent
- [DSH-GO](https://github.com/ccch1mneyyy/dsh-go)：部分实现参考

<div align="center">
<br>
<sub>本项目是社区项目，非 OpenCode 官方出品。觉得好用的话，欢迎点个 ⭐</sub>
</div>
