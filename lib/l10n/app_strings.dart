import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLanguage { system, zh, en }

class AppLanguageController extends Notifier<AppLanguage> {
  static const prefsKey = 'app.language';
  static AppLanguage initial = AppLanguage.system;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(prefsKey);
      initial = AppLanguage.values.firstWhere(
        (language) => language.name == value,
        orElse: () => AppLanguage.system,
      );
    } catch (_) {}
  }

  @override
  AppLanguage build() => initial;

  Future<void> set(AppLanguage language) async {
    if (state == language) return;
    state = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, language.name);
  }
}

final appLanguageProvider = NotifierProvider<AppLanguageController, AppLanguage>(
  AppLanguageController.new,
);

String resolveLanguageCode(AppLanguage language, Locale systemLocale) => switch (language) {
      AppLanguage.zh => 'zh',
      AppLanguage.en => 'en',
      AppLanguage.system => systemLocale.languageCode.toLowerCase() == 'zh' ? 'zh' : 'en',
    };

String currentLanguageCode = 'zh';

bool get appIsZh => currentLanguageCode == 'zh';

String trg(String zh, String en) => appIsZh ? zh : en;

class AppLocaleScope extends InheritedWidget {
  const AppLocaleScope({super.key, required this.language, required super.child});

  final String language;

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLocaleScope>()?.language ?? currentLanguageCode;

  static String translate(BuildContext context, String zh) {
    final language = of(context);
    if (language == 'zh') return zh;
    return _en[zh] ?? zh;
  }

  @override
  bool updateShouldNotify(AppLocaleScope oldWidget) => oldWidget.language != language;
}

extension AppLocaleContext on BuildContext {
  bool get isZh => AppLocaleScope.of(this) == 'zh';

  String tr(String zh) => AppLocaleScope.translate(this, zh);

  String tx(String zh, String en) => isZh ? zh : en;
}

final Map<String, String> _en = {
  '权限请求': 'Permission request',
  '允许一次': 'Allow once',
  '始终允许': 'Always allow',
  '拒绝': 'Deny',
  '需要你的回答': 'Your answer is needed',
  '提交回答': 'Submit answer',
  '跳过': 'Skip',
  '自定义回答…': 'Custom answer…',
  '回到底部': 'Back to bottom',
  '已撤回到该消息，后续消息已隐藏；可在输入框修改后重新发送':
      'Reverted to this message; later messages are hidden. Edit in the input and send again.',
  '恢复': 'Restore',
  '默认模型': 'Default model',
  '返回': 'Back',
  '新对话': 'New chat',
  '新建对话': 'New chat',
  'Fork 失败，请查看错误信息': 'Fork failed; check the error',
  '撤回失败，请查看错误信息': 'Revert failed; check the error',
  '已撤回，内容已填入输入框': 'Reverted; text copied to input',
  '解释这个仓库的结构': "Explain this repository's structure",
  '修复构建错误': 'Fix the build error',
  '为这个模块写测试': 'Write tests for this module',
  '开始对话': 'Start a conversation',
  'OpenCode 可以在当前项目里读取、修改和运行代码':
      'OpenCode can read, edit, and run code in this project',
  '对话（禁用tools）': 'Chat (tools disabled)',
  '正常询问': 'Ask normally',
  '自动允许': 'Auto-allow',
  '只进行纯对话，不调用任何工具': 'Pure conversation only; no tools are called',
  '工具需要授权时弹出确认': 'Ask for confirmation when tools need authorization',
  '自动允许工具权限申请': 'Automatically allow tool permission requests',
  '权限选择': 'Permissions',
  '当前模型不支持图片输入，请切换到带「识图」标记的模型':
      'This model does not support image input. Switch to a model marked “Vision”.',
  '更多操作': 'More actions',
  '给 OpenCode 发消息…': 'Message OpenCode…',
  '停止': 'Stop',
  '发送': 'Send',
  '添加图片': 'Add image',
  '拍照': 'Take photo',
  '压缩上下文': 'Compact context',
  '分享会话': 'Share session',
  '任务清单': 'Todo list',
  '管理模型': 'Manage models',
  '已请求压缩上下文，完成后自动更新': 'Context compaction requested; it will update when complete',
  '已开启会话分享': 'Session sharing enabled',
  '当前模型不支持图片输入，请先切换到带「识图」标记的模型':
      'This model does not support image input. Switch to a model marked “Vision” first.',
  '选择模型': 'Select model',
  '使用服务器配置的默认模型': "Use the server's configured default model",
  '自定义': 'Custom',
  '思考': 'Thinking',
  '识图': 'Vision',
  '选择 Agent': 'Select Agent',
  '调试': 'Debug',
  '后台运行权限（通知 / 电池 / 自启动）': 'Background permissions (notifications / battery / autostart)',
  '本机 Ubuntu 容器': 'Local Ubuntu container',
  '重新启动本机容器': 'Restart local container',
  '启动本机容器': 'Start local container',
  '正在准备容器…': 'Preparing container…',
  '首次启动会解压内置 Ubuntu rootfs，约需 1–3 分钟；之后直接启动 OpenCode 服务（127.0.0.1:4097）。':
      'The first launch extracts the bundled Ubuntu rootfs (about 1–3 minutes); afterwards it starts the OpenCode service directly (127.0.0.1:4097).',
  '或连接远程 OpenCode 服务': 'Or connect to a remote OpenCode server',
  '远程服务': 'Remote server',
  '在电脑上运行 opencode serve，手机通过局域网访问':
      'Run opencode serve on your computer and access it over LAN from your phone',
  '服务器地址': 'Server address',
  '服务器密码（可选）': 'Server password (optional)',
  '连接远程服务': 'Connect to remote server',
  '电脑端示例：opencode serve --hostname 0.0.0.0 --port 4096':
      'Example on computer: opencode serve --hostname 0.0.0.0 --port 4096',
  '运行中': 'Running',
  '解压 rootfs': 'Extracting rootfs',
  '启动服务': 'Starting service',
  '启动失败': 'Failed to start',
  '已停止': 'Stopped',
  '未启动': 'Not started',
  '刷新': 'Refresh',
  '已复制全部调试信息': 'Copied all diagnostics',
  '复制全部': 'Copy all',
  '清空应用日志': 'Clear app logs',
  '运行状态': 'Runtime status',
  '（暂无）': '(none)',
  '复制': 'Copy',
  '已复制': 'Copied',
  '视图数据无法解析': 'Unable to parse view data',
  '视图格式有误': 'Invalid view format',
  '确认': 'Confirm',
  '取消': 'Cancel',
  '暂无数据': 'No data',
  '查看图片': 'View image',
  '图片无法显示': 'Unable to display image',
  '选择文本': 'Select text',
  '复制全文': 'Copy all',
  '关闭': 'Close',
  'AI 消息': 'AI message',
  '长按可选择部分内容': 'Long-press to select part of the content',
  '从这里 Fork 会话': 'Fork session from here',
  '重新生成': 'Regenerate',
  '撤回并填入输入框': 'Revert and fill input',
  '撤回这条消息及其后的内容': 'Revert this message and everything after it',
  '文件': 'File',
  '代码修改': 'Code changes',
  '模型调用失败': 'Model call failed',
  '思考中': 'Thinking',
  '输入': 'Input',
  '错误': 'Error',
  '输出': 'Output',
  '无详细内容': 'No details',
  '工具': 'Tool',
  '运行': 'Run',
  '读取': 'Read',
  '编辑': 'Edit',
  '搜索': 'Search',
  '浏览': 'Browse',
  '待办': 'Todos',
  '代理': 'Agent',
  '提问': 'Ask',
  '无法打开系统设置，请手动在系统设置中允许后台运行':
      'Could not open system settings. Allow background running manually in system settings.',
  '小米 / Redmi / POCO': 'Xiaomi / Redmi / POCO',
  '华为': 'Huawei',
  '荣耀': 'Honor',
  '三星': 'Samsung',
  '其他 Android 设备': 'Other Android devices',
  '允许后台高耗电': 'Allow high power usage in background',
  '省电策略设为「无限制」': 'Set battery policy to “Unrestricted”',
  '应用启动管理允许后台活动': 'Allow background activity in App launch management',
  '允许后台行为': 'Allow background activity',
  '电池设为「不受限制」': 'Set battery to “Unrestricted”',
  '允许后台运行': 'Allow background running',
  '允许发送通知': 'Allow notifications',
  '前台服务保活通知，避免服务被系统悄悄冻结':
      'Foreground service notification keeps the service from being frozen silently by the system',
  '去开启': 'Turn on',
  '忽略电池优化': 'Ignore battery optimization',
  '息屏或切到后台时，系统不限制容器进程':
      'Keeps the container process unrestricted when the screen is off or the app is in the background',
  '允许自启动': 'Allow autostart',
  '重启手机或服务被回收后，能自动拉起后台服务':
      'Automatically restarts the background service after a reboot or when it is reclaimed',
  '后台运行权限': 'Background permissions',
  '让本机服务一直在后台跑': 'Keep the local service running in the background',
  '本机 Ubuntu 和 OpenCode 要在后台持续运行。Android 会冻结后台应用，通知、电池优化和厂商省电策略都可能让服务断掉。照着下面逐项开启即可，所有 Android 品牌通用。':
      'The local Ubuntu and OpenCode need to stay running in the background. Android freezes background apps, and notifications, battery optimization, and vendor power policies can all stop the service. Enable the items below; this works on all Android brands.',
  '正在检测': 'Checking',
  '当前环境无法读取系统权限状态，请手动在系统设置中允许本应用后台运行、关闭电池优化并开启自启动。':
      'This environment cannot read system permission status. Manually allow background running, disable battery optimization, and enable autostart for this app in system settings.',
  '打开应用详情': 'Open app details',
  '已经开完还没生效？点这里打开应用详情再确认一次；本页随时可从「设置 › 后台运行权限」重新进入。':
      'Already enabled but not taking effect? Open app details to verify. You can return here anytime from Settings › Background permissions.',
  '完成，继续': 'Done, continue',
  '开启上面各项后继续': 'Enable the items above to continue',
  '已确认开启': 'Confirmed enabled',
  '已开启': 'Enabled',
  '我已开启': "I've enabled it",
  '再去一次': 'Open again',
  '去设置': 'Open settings',
  '待确认': 'Needs confirmation',
  '未开启': 'Not enabled',
  '模型管理': 'Model management',
  '自定义供应商与模型配置': 'Custom provider and model settings',
  '添加': 'Add',
  '自定义供应商': 'Custom providers',
  '还没有自定义供应商': 'No custom providers yet',
  '添加 Base URL 和 API Key，自动拉取并选择模型':
      'Add a Base URL and API key to fetch and select models automatically',
  '内置供应商': 'Built-in providers',
  '删除供应商？': 'Delete provider?',
  '删除': 'Delete',
  '显示名称': 'Display name',
  '供应商 ID': 'Provider ID',
  '保存后用作 providerID，仅支持小写字母、数字和 -':
      'Used as providerID after saving; lowercase letters, digits, and - only',
  '接口协议': 'API protocol',
  'OpenAI 兼容 (/chat/completions)': 'OpenAI compatible (/chat/completions)',
  '连接配置': 'Connection',
  '留空则保持原有 Key': 'Leave blank to keep the existing key',
  '仅保存在本机 OpenCode 配置中': 'Stored only in the local OpenCode configuration',
  '模型': 'Models',
  '获取中…': 'Fetching…',
  '获取模型': 'Fetch models',
  '填写 Base URL 和 API Key 后点击「获取模型」，或手动添加。':
      'Enter the Base URL and API key, then tap “Fetch models”, or add one manually.',
  '手动添加模型': 'Add model manually',
  '移除': 'Remove',
  '请先填写 Base URL': 'Enter a Base URL first',
  '模型 ID，例如 gpt-4o': 'Model ID, e.g. gpt-4o',
  '请填写显示名称、供应商 ID 和 Base URL': 'Enter a display name, provider ID, and Base URL',
  '供应商 ID 只能包含小写字母、数字、- 和 _':
      'Provider ID can only contain lowercase letters, digits, - and _',
  '请至少添加一个模型': 'Add at least one model',
  '全不选': 'Select none',
  '全选': 'Select all',
  '搜索模型': 'Search models',
  '模型配置': 'Model configuration',
  '上下文长度': 'Context length',
  '例如 128k / 200000': 'e.g. 128k / 200000',
  '最大输出长度': 'Max output length',
  '例如 32k / 8192': 'e.g. 32k / 8192',
  '能力': 'Capabilities',
  '识图（图片输入）': 'Vision (image input)',
  '支持发送图片给该模型': 'Allows sending images to this model',
  '思考（推理）': 'Thinking (reasoning)',
  '显示并保留思考过程': 'Show and retain the reasoning process',
  '思考强度档位': 'Reasoning effort levels',
  'low,medium,high（留空使用默认）': 'low,medium,high (leave blank for default)',
  '工具调用': 'Tool calling',
  '允许模型调用 bash/读写文件等工具': 'Allow the model to call tools such as bash and file read/write',
  '输入价格 / 1M': 'Input price / 1M',
  '输出价格 / 1M': 'Output price / 1M',
  '上下文长度影响 OpenCode 的压缩与用量显示；识图和思考能力会影响模型选择器标签。':
      'Context length affects OpenCode compaction and usage display; vision and thinking capabilities affect model selector tags.',
  '会话': 'Sessions',
  '终端': 'Terminal',
  '搜索会话或目录': 'Search sessions or directories',
  '还没有会话': 'No sessions yet',
  '没有匹配的会话': 'No matching sessions',
  '点击右下角 + 开始新对话': 'Tap + at the bottom right to start a new chat',
  '更早': 'Earlier',
  '今天': 'Today',
  '昨天': 'Yesterday',
  '本周': 'This week',
  '重命名会话': 'Rename session',
  '会话标题': 'Session title',
  '保存': 'Save',
  '删除会话？': 'Delete session?',
  '未命名会话': 'Untitled session',
  '重试中': 'Retrying',
  '空闲': 'Idle',
  '已撤回': 'Reverted',
  '默认目录': 'Default directory',
  '重命名': 'Rename',
  '设置': 'Settings',
  '连接方式': 'Connection',
  '服务地址': 'Server address',
  'OpenCode 版本': 'OpenCode version',
  '容器状态': 'Container status',
  '后台运行权限（防冻结 / 保持连接）': 'Background permissions (prevent freezing / stay connected)',
  '模型管理（自定义供应商 / 模型配置）': 'Model management (custom providers / model settings)',
  '调试日志与运行状态': 'Debug logs and runtime status',
  '停止本机容器': 'Stop local container',
  '断开并切换服务器': 'Disconnect and switch server',
  '外观与触感': 'Appearance & feel',
  '主题色': 'Accent color',
  '背景图': 'Background image',
  '上传背景图': 'Upload background',
  '更换背景图': 'Change background',
  '清除': 'Clear',
  '模糊图片': 'Blur image',
  '虚化自定义背景图，保证文字清晰': 'Blur the custom background to keep text readable',
  '模糊程度': 'Blur amount',
  '液态玻璃': 'Liquid glass',
  '透明度': 'Transparency',
  '高光亮度': 'Highlight',
  '触感反馈': 'Haptics',
  '点击、长按、切换时的震动': 'Vibration on tap, long-press, and toggles',
  '回复输出时轻震': 'Subtle haptics for responses',
  '流式文字与工具调用的细腻节拍': 'Fine pulse for streamed text and tool calls',
  '振动强度': 'Vibration strength',
  '自定义主题色': 'Custom accent color',
  '(已截断)': '(truncated)',
  '例如：我的中转站': 'e.g. My relay',
  '基本信息': 'Basic info',
  '添加供应商': 'Add provider',
  '编辑供应商': 'Edit provider',
  '完成': 'Done',
  '色相': 'Hue',
  '饱和度': 'Saturation',
  '亮度': 'Brightness',
  '语言': 'Language',
  '跟随系统': 'Follow system',
  '本机容器未启动：请先在首页启动本机容器': 'Local container is not running; start it on the home screen first',
  '无法读取本机容器状态': 'Unable to read local container status',
  '终端启动失败，请确认本机容器正在运行': 'Terminal failed to start; confirm the local container is running',
  '终端仅支持本机 Ubuntu 容器。\n请连接本机容器后使用。':
      'The terminal only supports the local Ubuntu container.\nConnect the local container to use it.',
  '本机容器未就绪': 'Local container is not ready',
  '重新启动终端': 'Restart terminal',
  '重新检查容器': 'Check container again',
  '仅支持本机容器': 'Local container only',
  '本机 Ubuntu 容器 · 未连接': 'Local Ubuntu container · disconnected',
  '正在启动 Shell…': 'Starting shell…',
  'Shell 已结束': 'Shell ended',
  '新建终端': 'New terminal',
  '刚刚': 'Just now',
  '备份与还原': 'Backup & restore',
  '备份容器': 'Back up container',
  '从img还原': 'Restore from img',
  '备份本机容器？': 'Back up local container?',
  '备份将先停止正在运行的本机容器，完成后自动重新启动；仅打包本机 Linux 容器的全部数据。':
      'Backup stops the running local container and restarts it afterward. It packs all data in the local Linux container only.',
  '开始备份': 'Start backup',
  '确认还原容器？': 'Restore container?',
  '当前操作会擦除已有的所有数据并写入备份的镜像':
      'This will erase all existing data and write the backup image',
  '继续还原': 'Restore',
  '正在打包容器…': 'Packing container…',
  '正在保存备份镜像…': 'Saving backup image…',
  '正在还原容器…': 'Restoring container…',
  '备份已取消': 'Backup canceled',
  '容器镜像已还原': 'Container image restored',
  '本机容器尚未初始化，请先启动一次完成解压': 'Local container is not initialized; start it once to unpack the runtime',
  '容器正在启动或解压，请稍候再试': 'The container is starting or unpacking; try again in a moment',
  '停止本机容器超时，请稍候再试': 'Timed out stopping the local container; try again in a moment',
  '无法读取应用存储路径': 'Unable to read app storage paths',
  '所选文件不是 And OC 备份镜像': 'The selected file is not an And OC backup image',
  '备份镜像格式不受支持': 'Unsupported backup image format',
  '备份镜像缺少版本信息': 'Backup image has no version information',
  '备份镜像缺少 /root 目录': 'Backup image is missing the /root directory',
  '备份镜像缺少 OpenCode 运行时': 'Backup image is missing the OpenCode runtime',
  '无法读取所选的备份镜像': 'Unable to read the selected backup image',
  '另一个备份或还原操作正在进行': 'Another backup or restore is already running',
  '系统文件选择器不可用': 'System file picker is unavailable',
  '保存备份镜像失败': 'Failed to save the backup image',
  '备份失败': 'Backup failed',
  '还原容器失败': 'Failed to restore container',
  '无法读取容器状态': 'Unable to read container status',
  '备份文件无效': 'Invalid backup file',
  '从本机 img 文件': 'From local img file',
  '从远端存储选择 img': 'Choose img from remote storage',
  '使用系统文件选择器保存 img 文件': 'Use the system file picker to save an img file',
  '使用系统文件选择器选择备份镜像': 'Use the system file picker to choose a backup image',
  '保存到本机文件': 'Save to local file',
  '保存到远端存储': 'Save to remote storage',
  '匿名可留空': 'Leave blank for anonymous',
  '协议': 'Protocol',
  '备份和还原全程流式读写，不会在本地保存临时 img 文件。': 'Backup and restore stream data end to end without saving a temporary img file locally.',
  '密码': 'Password',
  '尚未配置远端存储': 'Remote storage is not configured',
  '忽略证书校验（自签名证书）': 'Ignore certificate validation (self-signed certificates)',
  '无法连接远端存储': 'Unable to connect to remote storage',
  '用户名': 'Username',
  '端口': 'Port',
  '端口无效': 'Invalid port',
  '请填写服务器地址': 'Enter the server address',
  '请填写远端目录': 'Enter the remote directory',
  '远端备份文件不存在': 'The remote backup file does not exist',
  '远端存储认证失败': 'Remote storage authentication failed',
  '远端存储设置': 'Remote storage settings',
  '远端存储配置无效': 'Invalid remote storage configuration',
  '远端没有可还原的 img 文件': 'No restorable img files on the remote storage',
  '远端目录': 'Remote directory',
  '选择保存位置': 'Choose save location',
  '选择恢复来源': 'Choose restore source',
  '选择远端备份': 'Choose remote backup',
  '配置远端存储': 'Configure remote storage',
  '重试': 'Retry',
  '保存到本机固定目录': 'Save to fixed local folder',
  '备份到另一个 OC 客户端（扫码）': 'Back up to another OC client (scan QR)',
  '对方打开“从另一个 OC 客户端还原”后扫描其二维码':
      'Have the other device open “Restore from another OC client”, then scan its QR code',
  '从本机备份选择': 'Choose from local backups',
  '从另一个 OC 客户端还原（扫码）': 'Restore from another OC client (scan QR)',
  '在本机启动接收服务，另一台设备扫码发送备份':
      'Start a receiver on this device and let the other device scan to send a backup',
  '固定目录：/oc-pocket-backups': 'Fixed folder: /oc-pocket-backups',
  '固定备份目录': 'Fixed backup folder',
  '固定目录': 'Fixed folder',
  '历史记录': 'History',
  '从历史记录移除': 'Remove from history',
  '还原容器': 'Restore container',
  '本机备份不存在': 'Local backup does not exist',
  '无法读取本机备份目录': 'Unable to read the local backup folder',
  '未找到可用地址': 'No usable address found',
  '接收端地址无法连接': 'Unable to connect to the receiver address',
  '无法启动接收服务': 'Unable to start the receiver service',
  '本机备份目录没有可还原的 img 文件': 'No restorable img files in the local backup folder',
  '选择本机备份': 'Choose local backup',
  '正在启动接收服务…': 'Starting receiver service…',
  '从另一个 OC 客户端还原': 'Restore from another OC client',
  '等待另一台设备发送备份…': 'Waiting for another device to send a backup…',
  '新收到': 'New',
  '正在探测可用地址并测速…': 'Probing addresses and testing transfer speed…',
  '二维码无效，请扫描接收端页面上的二维码': 'Invalid QR code; scan the QR code on the receiver page',
  '在另一台设备打开 设置 → 备份与还原 → 备份容器，选择“备份到另一个 OC 客户端”，扫描上方二维码。':
      'On the other device open Settings → Backup & restore → Back up container, choose “Back up to another OC client”, and scan the QR code above.',
  '扫描接收端二维码': 'Scan receiver QR code',
  '请将另一台设备“从另一个 OC 客户端还原”页面上的二维码放入取景框':
      'Place the QR code from the other device’s “Restore from another OC client” page inside the frame',
  '需要相机权限才能扫描二维码': 'Camera permission is required to scan QR codes',
  '自动展开当前 thinking': 'Auto-expand active thinking',
  '流式生成时默认展开当前 thinking，可随时点击收起':
      'Expand active thinking while streaming; tap to collapse at any time',
};
