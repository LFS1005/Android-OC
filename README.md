# Android-OC

A lean Android client for OpenCode (Flutter): remote or local Ubuntu container runtime, liquid-glass UI, interactive PTY terminal, custom background, and background permission guidance.

## Build

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```

Requirements:
- Flutter (Dart ^3.12.2), Android SDK, arm64 device
- `android/app/src/main/assets/runtime/rootfs.pak` (Ubuntu arm64 rootfs archive, ~103 MB) is excluded from Git because it exceeds GitHub's file size limit. Provide it in the build environment before building.
- `android/app/src/main/jniLibs/arm64-v8a/*.so` contains the proot runtime binaries.

## Features

- Connect to a remote OpenCode server or start a local proot Ubuntu container
- Server-sent events with reconnect/resync
- Interactive xterm/PTY terminal with shortcut keys
- Background permission guide (notifications, battery optimization, vendor settings)
- Foreground keep-alive service
- Liquid-glass UI, haptic feedback, Inter launch animation
