import 'package:flutter/material.dart';

const sections = {
  'interface': (Icons.palette_outlined, '自定义与外观', '主题、材质与页面布局'),
  'playback': (Icons.radio_outlined, '播放与音频输出', '设备、输出链路与播放行为'),
  'lyrics': (Icons.lyrics_outlined, '歌词与封面', '歌词来源、桌面歌词与封面'),
  'sources': (Icons.devices_outlined, '媒体源与曲库', '本地文件夹与网络源同步'),
  'cache': (Icons.storage_outlined, '缓存与在线服务', '缓存清理、在线匹配与 Last.fm'),
  'system': (Icons.keyboard_outlined, '常规、快捷键与系统', '启动、热键与系统集成'),
  'advanced': (Icons.info_outline, '备份、诊断与关于', '关于与更新、配置导入导出、日志')
};
const items = {
  'interface': {
    '应用程序样式预设': '导入 导出 JSON 恢复默认',
    '主题、配色与材质':
        'theme zhuti 深色 浅色 AMOLED 纯黑 液态玻璃 磨砂 圆角 Material 颜色源 调色板 对比度 动态取色',
    '动效速度': '减弱动态效果 motion',
    '导航栏编辑': '导航轨放右侧',
    '主页区块编排': '首页编排 shouye Hero 顶部统计卡片 封面墙 横向大卡 宽幅横条 紧凑横条 列表 重置主页布局',
    '媒体库与详情页': '网格列数 网格间距 网格文字居中 显示项目数量 详情页页眉 动态取色 正在播放封面 唱片',
    '默认生成封面': '头像样式 封面生成 artwork'
  },
  'playback': {
    '实时音频信号链路': '采样率 位深 bit-perfect sample rate',
    '输出设备与模式': 'WASAPI 共享 独占 ASIO device shuchu',
    '原生音频引擎': 'native',
    '流式解码起播': 'streaming',
    'HiFi 软件音量': 'volume',
    '输出缓冲': 'buffer',
    'DSD 输出方式': 'PCM Native',
    'DoP 容器摆位': '24位 32位',
    'ASIO 后台喂料': 'feeder',
    '设备 DSP 自动记忆': '保存当前设备 DSP 配置',
    '播放速度': 'speed',
    '变速保调': 'pitch',
    '交叉淡化': '淡入淡出 无缝播放 crossfade gapless',
    'A-B 循环': '设 A 点 设 B 点',
    '睡眠定时器': 'sleep shuimian',
    'DSP 与参数 EQ 机架': 'FluidEQ 流体均衡 回放增益 ReplayGain SRC 升频 音效工作台 均衡器'
  },
  'lyrics': {
    '歌词来源优先级': '在线歌词 翻译 逐字 lyrics geci 歌词来源',
    '桌面歌词设置': '字体 竖排 desktop 桌面歌词',
    '缺封面时自动下载': '自动匹配 自动获取 保存 cover fengmian 封面获取 封面目录'
  },
  'sources': {
    '添加本地媒体源': '文件夹 folder wenjianjia',
    '新建网络源':
        'WebDAV 百度网盘 Jellyfin Emby SMB SSHFS Subsonic 编辑网络源 测试连接 浏览根目录 授权 认证方式 令牌 密码',
    '立即同步': '扫描同步 刷新来源状态 取消同步 scan sync'
  },
  'cache': {
    '清理封面缓存': 'cover cache huancun',
    '清理转码缓存': 'transcode',
    '清理最近播放': '历史记录',
    '在线搜索默认平台': '在线匹配 在线服务 在线搜索',
    '启用 Last.fm 收听记录提交': 'lastfm scrobble 收听记录 Last.fm'
  },
  'system': {
    '全局热键': '快捷键 rejian kuaijiejian hotkey shortcut',
    '随 Windows 启动': '开机启动 startup 开机自启',
    '点击关闭按钮时': '托盘 最小化 tray 关闭行为',
    '接入系统媒体控制': 'SMTC 媒体键',
    '文件关联': '注册 默认应用'
  },
  'advanced': {
    '导出设置备份到文件': 'backup beifen',
    '从文件恢复设置备份': '导入 restore',
    '恢复默认设置': '重置 reset',
    '连接与后台诊断信息': '日志 log diagnostics',
    '关于、更新与诊断': '关于 about 版本 更新日志 release notes 自动检查更新',
    '在线检查更新': 'update gengxin 新版本 下载 安装'
  }
};
bool belongsTo(String section, Map d) {
  final id = '${d['id']}', group = '${d['group']}';
  if (id.startsWith('Dsd') || id.startsWith('Dop')) return false;
  return switch (section) {
    'lyrics' => group == 'lyrics' || group == 'desktopLyrics',
    'sources' => group == 'library',
    'system' => ['general', 'mini', 'system'].contains(group),
    'cache' => group == 'storage' ||
        [
          'TranscodeCacheLimitMb',
          'WebDavCacheLimitMb',
          'OnlineSearchDefaultSource',
          'EnableLastFm',
          'LastFmNowPlaying',
          'LastFmLeastSeconds',
          'LastFmLeastPercent'
        ].contains(id),
    _ => false,
  };
}

Iterable<String> matches(String section, String query, List<Map> defs) sync* {
  final (_, title, description) = sections[section]!;
  final entries = {...items[section]!};
  for (final d in defs.where((d) => belongsTo(section, d))) {
    final name = '${d['label'] ?? ''}'.replaceAll('ECHO', '原生音频');
    if (name.isNotEmpty)
      entries[name] =
          "${entries[name] ?? ''} ${d['note']} ${d['id']} ${d['options']}";
  }
  final needle = query.toLowerCase();
  final hits = entries.entries
      .where((e) => '${e.key} ${e.value}'.toLowerCase().contains(needle));
  if (hits.isEmpty && '$title $description'.toLowerCase().contains(needle)) {
    yield* entries.keys;
  } else {
    yield* hits.map((e) => e.key);
  }
}
