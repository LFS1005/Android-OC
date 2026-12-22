<div align="center">

<img src="docs/readme/hero.jpg" width="100%" alt="Android-OC">

<a href="README.md">简体中文</a> · <b>English</b>

**An AI coding agent in your pocket · OpenCode + on-device Ubuntu + Liquid Glass UI**

<a href="https://github.com/LFS1005/Android-OC/releases"><img src="https://img.shields.io/github/v/tag/LFS1005/Android-OC?style=flat-square&labelColor=1B1C23&color=4DA3FF&label=version" alt="version"></a>
<a href="https://github.com/LFS1005/Android-OC/stargazers"><img src="https://img.shields.io/github/stars/LFS1005/Android-OC?style=flat-square&labelColor=1B1C23&color=FFD60A" alt="stars"></a>
<img src="https://img.shields.io/badge/Android-8.0%2B-30D158?style=flat-square&labelColor=1B1C23&logo=android&logoColor=white" alt="Android">
<img src="https://img.shields.io/badge/Flutter-Dart_3.12%2B-64D2FF?style=flat-square&labelColor=1B1C23&logo=flutter&logoColor=white" alt="Flutter">
<img src="https://img.shields.io/badge/OpenCode-1.19.6-BF5AF2?style=flat-square&labelColor=1B1C23" alt="OpenCode">
<img src="https://img.shields.io/badge/Ubuntu-24.04-FF9F0A?style=flat-square&labelColor=1B1C23&logo=ubuntu&logoColor=white" alt="Ubuntu">

<a href="#features">Highlights</a> · <a href="#start">Getting started</a> · <a href="#arch">Architecture</a> · <a href="#compare">Comparison</a> · <a href="#faq">FAQ</a>

</div>

---

**Android-OC** brings [OpenCode](https://github.com/anomalyco/opencode) to Android, redesigned for touch, mobile networks and background use. No Termux or VM to set up: one APK lets you read, edit and run code on your phone. The app interface is currently in Chinese.

<a id="features"></a>

## ✨ Highlights

<table>
<tr>
<td width="34%" align="center"><img src="docs/screenshots/25-40-50.jpg" width="260" alt="Agent workflow"></td>
<td width="66%" valign="middle">

### See every step

- Thinking, reads, edits and commands as expandable steps
- Added and removed line counts on edits
- Live output speed and context usage
- Cards for permission requests and questions

</td>
</tr>
</table>

<table>
<tr>
<td width="66%" valign="middle">

### Built for touch

- Quick-start prompts
- Camera and image input
- Slash commands and stop at any time
- Fork or revert from a message, compact long chats

</td>
<td width="34%" align="center"><img src="docs/screenshots/26-09-00.jpg" width="260" alt="New session"></td>
</tr>
</table>

<table>
<tr>
<td width="34%" align="center"><img src="docs/screenshots/26-19-20.jpg" width="260" alt="Model picker"></td>
<td width="66%" valign="middle">

### Your choice of model

- Switch models inside a session
- Reasoning, vision and context labels
- Add custom providers and fetch their model lists

</td>
</tr>
</table>

<table>
<tr>
<td width="66%" valign="middle">

### A pocket workspace

- Sessions grouped by date, searchable by title or directory
- Built-in xterm terminal into the container
- Foreground service with vendor-specific permission guide

</td>
<td width="34%" align="center"><img src="docs/screenshots/29-48-09.jpg" width="260" alt="Session list"></td>
</tr>
</table>

> 🔌 You can also connect to a **remote OpenCode server**.

<a id="themes"></a>

## 🎨 Personalization

Accent color, background image and blur, glass transparency, highlight and haptics are adjustable.

<table>
<tr>
<td width="25%" align="center"><img src="docs/screenshots/25-48-03.jpg" alt="Blue"><br><sub>Blue</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/28-39-71.jpg" alt="Green"><br><sub>Green</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/28-42-49.jpg" alt="Red"><br><sub>Red</sub></td>
<td width="25%" align="center"><img src="docs/screenshots/29-39-24.jpg" alt="Custom background"><br><sub>Custom background</sub></td>
</tr>
</table>

<a id="start"></a>

## 🚀 Getting started

**Requirements:** arm64 device with Android 8.0+. 6 GB RAM and 2 GB free storage or more recommended.

### Install

1. Get the APK from [Releases](https://github.com/LFS1005/Android-OC/releases)
2. Choose the local Ubuntu container (first unpack takes 1–3 minutes) or enter a remote server
3. Grant notification and battery optimization exemptions
4. Pick a model and start chatting

### Build from source

You need Flutter (Dart 3.12+), the Android SDK, Python 3 and `dpkg-deb`. The rootfs is not in the repository, so generate it first.

```bash
git clone https://github.com/LFS1005/Android-OC.git
cd Android-OC
python3 tooling/build_rootfs.py
flutter pub get
flutter build apk --release --target-platform android-arm64
```

<a id="arch"></a>

## 🧩 Architecture

```mermaid
flowchart LR
    UI["Flutter UI<br/>native UI"] -->|HTTP / SSE| S["opencode serve<br/>127.0.0.1:4097"]
    UI -->|PTY| B["bash"]
    subgraph C["proot · Ubuntu 24.04"]
        S
        B
    end
    K["keep-alive service"] -.-> C
    UI -.->|remote mode| R["remote OpenCode"]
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

## ⚖️ Comparison

Pick Android-OC for a focused OpenCode experience, or [DSH-GO](https://github.com/ccch1mneyyy/dsh-go) for an all-in-one app.

| Capability | opencode-cli | Android-OC | DSH-GO |
| --- | :---: | :---: | :---: |
| Mobile GUI | — | ● | ● |
| One-step phone setup | — | ● | ● |
| Local runtime | Host dependent | proot Ubuntu 24.04 | Multi-platform |
| OpenCode support | ● | ● | ● |
| Agents | 1 | 1 | 10+ |
| Multi-device | — | Remote connection | SSH / Remote / Agent Hive |
| Terminal | System | xterm + PTY | Multiple |
| Background keep-alive | — | ● | ● |
| Plugins & MCP | — | — | ● |
| Phone automation | — | — | ● |
| Voice & calls | — | — | ● |
| Auto update | — | — | ● |

<a id="faq"></a>

## ❓ FAQ

<details>
<summary><b>Do I need root?</b></summary>

No. Ubuntu runs in user space through proot.

</details>

<details>
<summary><b>Are 32-bit or x86 devices supported?</b></summary>

No, only `arm64-v8a` is built.

</details>

<details>
<summary><b>What needs a network?</b></summary>

Calls to cloud models and package downloads need a network.

</details>

<details>
<summary><b>Tasks stop in the background?</b></summary>

Allow notifications, ignore battery optimization, and enable your vendor's autostart and background settings.

</details>

<details>
<summary><b>Is remote access secure?</b></summary>

Use HTTPS or a VPN and set a server password. The app allows plain HTTP, so do not expose the server on public networks.

</details>

<a id="contributing"></a>

## 🤝 Contributing

[Issues](https://github.com/LFS1005/Android-OC/issues) and [pull requests](https://github.com/LFS1005/Android-OC/pulls) are welcome. Please include device model, Android version and steps to reproduce.

## 🙏 Credits

- [OpenCode](https://github.com/anomalyco/opencode): the core agent
- [DSH-GO](https://github.com/ccch1mneyyy/dsh-go): reference for parts of the implementation

<div align="center">
<br>
<sub>A community project, not affiliated with OpenCode. If you like it, leave a ⭐</sub>
</div>
