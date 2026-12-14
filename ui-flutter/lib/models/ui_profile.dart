import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

const generatedArtStyles = [
  'uappElevated',
  'classicQuad',
  'vinylFan',
  'minimalMono'
];
const navigationLabels = {
  'home': '主页',
  'library': '媒体库',
  'search': '搜索',
  'albums': '专辑',
  'artists': '艺术家',
  'playlists': '播放列表',
  'folders': '文件夹',
  'tags': '标签编辑',
  'settings': '设置'
};
const sectionStyles = ['grid', 'bigCard', 'banner', 'strip', 'list'];

class HomeSection {
  final String id, title, style, density;
  final bool visible;
  const HomeSection(this.id, this.title,
      {this.density = 'standard', this.visible = true, this.style = 'grid'});
  HomeSection copyWith({String? density, bool? visible, String? style}) =>
      HomeSection(id, title,
          density: density ?? this.density,
          visible: visible ?? this.visible,
          style: style ?? this.style);
  Map<String, dynamic> toJson() => {
        'density': density,
        'id': id,
        'title': title,
        'visible': visible,
        'style': style
      };
}

const defaultHomeSections = [
  HomeSection('recent', '最近添加的专辑'),
  HomeSection('rediscover', '重新发现专辑', style: 'bigCard'),
  HomeSection('lastPlayed', '最后播放的专辑', style: 'banner'),
  HomeSection('artists', '随机艺术家'),
  HomeSection('random', '随机专辑', style: 'strip'),
  HomeSection('continue', '继续播放专辑', style: 'strip'),
  HomeSection('tracks', '最常播放曲目', style: 'list')
];

/// Immutable, validated preferences. Unknown keys survive import for forward compatibility.
class UiProfile {
  final Map<String, dynamic> _data;
  UiProfile._(Map<String, dynamic> data) : _data = Map.unmodifiable(data);
  factory UiProfile() => UiProfile.fromJson(const {});
  factory UiProfile.fromJson(Map<String, dynamic> json) {
    final d = <String, dynamic>{
      'themeMode': 'dark',
      'colorSource': 'defaultBlue',
      'seedColorValue': 0xff5b8cff,
      'paletteStyle': 'tonalSpot',
      'contrastLevel': 'normal',
      'surfaceMaterial': 'solid',
      'motionSpeed': 1.0,
      'reducedMotion': false,
      'navItems': ['home', 'library', 'search', 'settings'],
      'navOnRight': false,
      'homeSections': defaultHomeSections.map((s) => s.toJson()).toList(),
      'showHero': true,
      'showStats': true,
      'libraryColumns': 4,
      'librarySpacing': 'normal',
      'centerGridText': false,
      'showItemCounts': true,
      'detailHeaderStyle': 'standard',
      'detailDynamicColor': true,
      'nowPlayingDiscStyle': 'disc',
      'generatedArtStyle': 'uappElevated',
      'artworkOverrides': <String, dynamic>{},
      'dynamicNowPlayingColor': true,
      'miniBarFloating': true,
      'miniBarLayout': 'pcStandard',
      'nowPlayingCoverRotate': true,
      'showAudioQualityBadge': true,
      'detailShowTrackNumber': true,
      'detailShowComposer': true,
      'lyricBold': true,
      'lyricKaraoke': false,
      'lyricFadeDistant': true,
      'lyricCentered': false,
      'cornerRadius': 12,
      'miniBarCornerRadius': 14,
      'nowPlayingCoverRadius': 50,
      'nowPlayingBgBlur': 24,
      'detailTwoPaneHeaderPercent': 38,
      'lyricMainSize': 26,
      'lyricTranslationSize': 16,
      'lyricLineSpacing': 18,
      'seekBarStyle': 'waveform',
      'libraryCardDensity': 'standard',
      if (json['nowPlayingDiscStyle'] == 'square') ...{
        'nowPlayingCoverRotate': false,
        'nowPlayingCoverRadius': 5
      },
      ...json,
      if (json.containsKey('darkMode')) 'themeMode': json['darkMode'],
      if (json.containsKey('accentSeed') && !json.containsKey('colorSource'))
        'colorSource': 'customSeed',
      if (json.containsKey('accentSeed')) 'seedColorValue': json['accentSeed'],
      if (json.containsKey('highContrast') &&
          !json.containsKey('contrastLevel'))
        'contrastLevel': json['highContrast'] == true ? 'high' : 'normal'
    };
    void choice(String key, List<String> values) {
      if (!values.contains(d[key])) throw FormatException('无效选项：$key');
    }

    d.remove('darkMode');
    d.remove('accentSeed');
    d.remove('highContrast');
    choice('seekBarStyle', ['basic', 'wave', 'waveform']);
    choice('miniBarLayout', ['pcStandard', 'topProgress', 'symfoniumCompact']);
    choice('libraryCardDensity', ['compact', 'standard', 'comfortable']);
    for (final e in {
      'cornerRadius': (4, 20),
      'miniBarCornerRadius': (8, 32),
      'nowPlayingCoverRadius': (0, 50),
      'nowPlayingBgBlur': (0, 100),
      'detailTwoPaneHeaderPercent': (30, 48),
      'lyricMainSize': (18, 38),
      'lyricTranslationSize': (12, 24),
      'lyricLineSpacing': (8, 40)
    }.entries) {
      final v = d[e.key];
      if (v is! num || !v.isFinite) throw FormatException(e.key);
      d[e.key] = v.clamp(e.value.$1, e.value.$2).toDouble();
    }
    choice('themeMode', ['system', 'light', 'dark', 'amoled']);
    choice('colorSource', ['defaultBlue', 'customSeed', 'dynamicCover']);
    choice('paletteStyle',
        ['tonalSpot', 'neutral', 'vibrant', 'expressive', 'monochrome']);
    choice('contrastLevel', ['low', 'normal', 'high']);
    choice('surfaceMaterial', ['solid', 'frosted', 'liquidGlass']);
    choice('librarySpacing', ['compact', 'normal', 'loose']);
    choice('detailHeaderStyle', ['standard', 'compact', 'immersive']);
    choice('nowPlayingDiscStyle', ['disc', 'square']);
    choice('generatedArtStyle', generatedArtStyles);
    for (final key in [
      'dynamicNowPlayingColor',
      'miniBarFloating',
      'nowPlayingCoverRotate',
      'showAudioQualityBadge',
      'detailShowTrackNumber',
      'detailShowComposer',
      'lyricBold',
      'lyricKaraoke',
      'lyricFadeDistant',
      'lyricCentered',
      'navOnRight',
      'reducedMotion',
      'showHero',
      'showStats',
      'centerGridText',
      'showItemCounts',
      'detailDynamicColor'
    ]) {
      if (d[key] is! bool) throw FormatException('无效开关：$key');
    }
    if (d['motionSpeed'] is! num || !(d['motionSpeed'] as num).isFinite)
      throw const FormatException('无效动效速度');
    d['motionSpeed'] = (d['motionSpeed'] as num).clamp(0.5, 1.5).toDouble();
    if (d['seedColorValue'] is! int || d['libraryColumns'] is! int)
      throw const FormatException('无效颜色或列数');
    d['seedColorValue'] =
        0xff000000 | ((d['seedColorValue'] as int) & 0xffffff);
    d['libraryColumns'] = (d['libraryColumns'] as int).clamp(3, 6);
    final nav = (d['navItems'] as List)
        .whereType<String>()
        .where(navigationLabels.containsKey)
        .toSet()
        .toList();
    if (!nav.contains('home')) nav.insert(0, 'home');
    if (!nav.contains('settings')) nav.add('settings');
    d['navItems'] = List.unmodifiable(nav);
    final sections = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final raw in d['homeSections'] as List) {
      final s = Map<String, dynamic>.from(raw as Map);
      final original =
          defaultHomeSections.where((v) => v.id == s['id']).firstOrNull;
      if (original == null || !seen.add(original.id)) continue;
      if (s['visible'] is! bool || !sectionStyles.contains(s['style']))
        throw const FormatException('无效主页区块');
      sections.add(HomeSection(original.id, original.title,
              density: ['compact', 'comfortable'].contains(s['density'])
                  ? s['density']
                  : 'standard',
              visible: s['visible'],
              style: s['style'])
          .toJson());
    }
    for (final s in defaultHomeSections) {
      if (seen.add(s.id)) sections.add(s.toJson());
    }
    d['homeSections'] = sections;
    final overrides = Map<String, dynamic>.from(d['artworkOverrides'] as Map);
    for (final entry in overrides.values) {
      final a = Map<String, dynamic>.from(entry as Map);
      if (!['generated', 'file', 'url'].contains(a['source']))
        throw const FormatException('无效图像来源');
      if (a['source'] == 'generated' &&
          !generatedArtStyles.contains(a['style']))
        throw const FormatException('无效图像样式');
      if (a['source'] != 'generated' && a['location'] is! String)
        throw const FormatException('无效图像地址');
      for (final key in ['zoom', 'x', 'y']) {
        if (a[key] is! num || !(a[key] as num).isFinite)
          throw const FormatException('无效裁剪参数');
      }
      if ((a['zoom'] as num) < 1 ||
          (a['zoom'] as num) > 3 ||
          (a['x'] as num).abs() > 1 ||
          (a['y'] as num).abs() > 1) throw const FormatException('裁剪参数超出范围');
    }
    d['artworkOverrides'] = overrides;
    return UiProfile._(jsonDecode(jsonEncode(d)) as Map<String, dynamic>);
  }
  factory UiProfile.decode(String text) =>
      UiProfile.fromJson(Map<String, dynamic>.from(jsonDecode(text) as Map));
  Map<String, dynamic> toJson() =>
      jsonDecode(jsonEncode(_data)) as Map<String, dynamic>;
  String encode() => const JsonEncoder.withIndent('  ').convert(_data);
  UiProfile copyWith(Map<String, dynamic> changes) => UiProfile.fromJson({
        ...toJson(),
        if (changes.containsKey('highContrast'))
          'contrastLevel': changes['highContrast'] == true ? 'high' : 'normal',
        if (changes.containsKey('accentSeed')) 'colorSource': 'customSeed',
        if (changes.containsKey('nowPlayingDiscStyle')) ...{
          'nowPlayingCoverRadius':
              changes['nowPlayingDiscStyle'] == 'disc' ? 50 : 5,
          'nowPlayingCoverRotate': changes['nowPlayingDiscStyle'] == 'disc'
        },
        ...changes
      });
  bool get dynamicNowPlayingColor => _data['dynamicNowPlayingColor'];
  bool get miniBarFloating => _data['miniBarFloating'];
  bool get nowPlayingCoverRotate => _data['nowPlayingCoverRotate'];
  bool get showAudioQualityBadge => _data['showAudioQualityBadge'];
  bool get detailShowTrackNumber => _data['detailShowTrackNumber'];
  bool get detailShowComposer => _data['detailShowComposer'];
  bool get lyricBold => _data['lyricBold'];
  bool get lyricKaraoke => _data['lyricKaraoke'];
  bool get lyricFadeDistant => _data['lyricFadeDistant'];
  bool get lyricCentered => _data['lyricCentered'];
  double get cornerRadius => _data['cornerRadius'];
  double get miniBarCornerRadius => _data['miniBarCornerRadius'];
  double get nowPlayingCoverRadius => _data['nowPlayingCoverRadius'];
  double get nowPlayingBgBlur => _data['nowPlayingBgBlur'];
  double get detailTwoPaneHeaderPercent => _data['detailTwoPaneHeaderPercent'];
  double get lyricMainSize => _data['lyricMainSize'];
  double get lyricTranslationSize => _data['lyricTranslationSize'];
  double get lyricLineSpacing => _data['lyricLineSpacing'];
  String get darkMode => themeMode;
  int get accentSeed => seedColorValue;
  bool get highContrast => contrastLevel == 'high';
  String get libraryCardDensity => _data['libraryCardDensity'];
  double get libraryCardMaxWidth => switch (libraryCardDensity) {
        'compact' => 168,
        'comfortable' => 230,
        _ => 200
      };
  String get seekBarStyle => _data['seekBarStyle'];
  String get miniBarLayout => _data['miniBarLayout'];
  String toExportJson({String name = 'Celeste'}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': 'celeste-ui-profile',
        'version': 1,
        'name': name,
        'profile': {
          ..._data,
          'darkMode': darkMode,
          'accentSeed': accentSeed,
          'highContrast': highContrast
        }
      });
  String get themeMode => _data['themeMode'];
  String get colorSource => _data['colorSource'];
  int get seedColorValue => _data['seedColorValue'];
  String get paletteStyle => _data['paletteStyle'];
  String get contrastLevel => _data['contrastLevel'];
  String get surfaceMaterial => _data['surfaceMaterial'];
  double get motionSpeed => (_data['motionSpeed'] as num).toDouble();
  bool get reducedMotion => _data['reducedMotion'];
  bool get navOnRight => _data['navOnRight'];
  List<String> get navItems => List<String>.unmodifiable(_data['navItems']);
  List<HomeSection> get homeSections => (_data['homeSections'] as List)
      .map((s) => HomeSection(s['id'], s['title'],
          density: s['density'], visible: s['visible'], style: s['style']))
      .toList();
  bool get showHero => _data['showHero'];
  bool get showStats => _data['showStats'];
  int get libraryColumns => _data['libraryColumns'];
  String get librarySpacing => _data['librarySpacing'];
  bool get centerGridText => _data['centerGridText'];
  bool get showItemCounts => _data['showItemCounts'];
  String get detailHeaderStyle => _data['detailHeaderStyle'];
  bool get detailDynamicColor => _data['detailDynamicColor'];
  String get nowPlayingDiscStyle => _data['nowPlayingDiscStyle'];
  String get generatedArtStyle => _data['generatedArtStyle'];
  Map<String, dynamic> get artworkOverrides =>
      Map<String, dynamic>.from(toJson()['artworkOverrides']);
  bool get isDark => themeMode == 'dark' || themeMode == 'amoled';
  static Map<String, UiProfile> get presets => {
        '默认深蓝': UiProfile(),
        '纯黑 AMOLED': UiProfile()
            .copyWith({'themeMode': 'amoled', 'paletteStyle': 'neutral'}),
        '温暖极简浅色': UiProfile().copyWith({
          'themeMode': 'light',
          'colorSource': 'customSeed',
          'seedColorValue': 0xffac7650,
          'paletteStyle': 'neutral',
          'showStats': false
        })
      };
}

/// 一键应用的内置风格预设：由用户提供的 7 份 Symfonium 设置 JSON 精准转化。
/// 应用后仍可在自定义中心继续微调，或导出为 Celeste JSON 方案。
class BuiltInThemePreset {
  final String id, name, subtitle;
  final Color previewColor;
  final UiProfile profile;
  const BuiltInThemePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.previewColor,
    required this.profile,
  });
}

final List<BuiltInThemePreset> builtInThemePresets = [
  BuiltInThemePreset(
      id: 'studioFrosted',
      name: '录音室磨砂',
      subtitle: '深灰磨砂 · 居中大号逐字歌词',
      previewColor: const Color(0xffe2e8f0),
      profile: UiProfile().copyWith({
        'themeMode': 'dark',
        'surfaceMaterial': 'frosted',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffe2e8f0,
        'cornerRadius': 8,
        'seekBarStyle': 'basic',
        'miniBarLayout': 'pcStandard',
        'lyricMainSize': 30,
        'lyricBold': true,
        'lyricCentered': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 30
      })),
  BuiltInThemePreset(
      id: 'deepSeaCapsule',
      name: '深海双胶囊',
      subtitle: 'AMOLED 纯黑 · 橙色悬浮胶囊与波浪进度',
      previewColor: const Color(0xffff6600),
      profile: UiProfile().copyWith({
        'themeMode': 'amoled',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffff6600,
        'dynamicNowPlayingColor': true,
        'miniBarLayout': 'symfoniumCompact',
        'miniBarFloating': true,
        'seekBarStyle': 'wave',
        'lyricLineSpacing': 27
      })),
  BuiltInThemePreset(
      id: 'emeraldContrast',
      name: '翡翠高对比',
      subtitle: '荧光绿高对比 · 居中逐字歌词',
      previewColor: const Color(0xff00ff99),
      profile: UiProfile().copyWith({
        'themeMode': 'dark',
        'colorSource': 'customSeed',
        'seedColorValue': 0xff00ff99,
        'contrastLevel': 'high',
        'miniBarLayout': 'pcStandard',
        'seekBarStyle': 'basic',
        'lyricCentered': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 18
      })),
  BuiltInThemePreset(
      id: 'crimsonImmersive',
      name: '绯红沉浸',
      subtitle: '绯红磨砂 · 顶部通栏进度条',
      previewColor: const Color(0xffe22728),
      profile: UiProfile().copyWith({
        'themeMode': 'dark',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffe22728,
        'surfaceMaterial': 'frosted',
        'cornerRadius': 14,
        'miniBarLayout': 'topProgress',
        'lyricCentered': false,
        'lyricBold': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 25
      })),
  BuiltInThemePreset(
      id: 'stellarWaveform',
      name: '星曜波形',
      subtitle: '音频波形进度 · 高对比封面取色',
      previewColor: const Color(0xffff3300),
      profile: UiProfile().copyWith({
        'themeMode': 'dark',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffff3300,
        'contrastLevel': 'high',
        'dynamicNowPlayingColor': true,
        'cornerRadius': 16,
        'seekBarStyle': 'waveform',
        'miniBarLayout': 'symfoniumCompact',
        'lyricMainSize': 30,
        'lyricCentered': false,
        'lyricLineSpacing': 25
      })),
  BuiltInThemePreset(
      id: 'ultraBlackHalo',
      name: '极黑光晕',
      subtitle: '极黑高对比 · 满幅光晕与紧凑歌词',
      previewColor: const Color(0xff8ab4f8),
      profile: UiProfile().copyWith({
        'themeMode': 'amoled',
        'contrastLevel': 'high',
        'cornerRadius': 14,
        'nowPlayingBgBlur': 100,
        'seekBarStyle': 'basic',
        'lyricMainSize': 21,
        'lyricCentered': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 10
      })),
  BuiltInThemePreset(
      id: 'pureBlackHiFi',
      name: '纯黑 HiFi',
      subtitle: '纯黑白高对比 · 大行距粗体歌词',
      previewColor: const Color(0xffffffff),
      profile: UiProfile().copyWith({
        'themeMode': 'amoled',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffffffff,
        'contrastLevel': 'high',
        'cornerRadius': 8,
        'miniBarLayout': 'topProgress',
        'lyricMainSize': 30,
        'lyricBold': true,
        'lyricCentered': false,
        'lyricKaraoke': true,
        'lyricLineSpacing': 33
      }))
];

/// 「Celeste 默认」还原项：一键回到出厂深蓝 Material 3 外观。
final BuiltInThemePreset celesteDefaultPreset = BuiltInThemePreset(
    id: 'celesteDefault',
    name: 'Celeste 默认',
    subtitle: '还原出厂深蓝 Material 3 外观',
    previewColor: const Color(0xff5b8cff),
    profile: UiProfile());

class UiProfileController extends ChangeNotifier {
  static final instance = UiProfileController();
  UiProfile profile = UiProfile();
  Color? dynamicCoverSeed;
  String? error;
  final File? file;
  Future<void> _pending = Future.value();
  bool _disposed = false;
  UiProfileController({this.file});

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  File get storageFile =>
      file ??
      File(
          '${Platform.environment['APPDATA'] ?? Platform.environment['HOME'] ?? Directory.current.path}${Platform.pathSeparator}CelesteMusicPlayer${Platform.pathSeparator}flutter_ui_profile.json');
  Future<void> load() async {
    try {
      if (await storageFile.exists())
        profile = UiProfile.decode(await storageFile.readAsString());
      error = null;
    } catch (e) {
      error = '界面配置读取失败，已使用默认值：$e';
    }
    notifyListeners();
  }

  void update(UiProfile value) {
    profile = value;
    notifyListeners();
    final content = value.encode();
    _pending = _pending.then((_) async {
      try {
        await storageFile.parent.create(recursive: true);
        final temp = File('${storageFile.path}.tmp');
        await temp.writeAsString(content, flush: true);
        if (await storageFile.exists())
          await storageFile.copy('${storageFile.path}.bak');
        await temp.rename(storageFile.path);
        error = null;
      } catch (e) {
        error = '界面配置保存失败：$e';
        if (!_disposed) notifyListeners();
      }
    });
  }

  Future<void> flush() => _pending;
  void patch(Map<String, dynamic> changes) => update(profile.copyWith(changes));
  void importJson(String text) => importFromJson(text);
  String importFromJson(String raw) {
    final root = jsonDecode(raw);
    if (root is! Map<String, dynamic>)
      throw const FormatException('需要 JSON 对象');
    if (root['style'] is! String) {
      final wrapped = root.containsKey('format');
      if (wrapped &&
          (root['format'] != 'celeste-ui-profile' || root['version'] != 1))
        throw const FormatException('不支持的方案版本');
      final data = wrapped ? root['profile'] : root;
      if (data is! Map<String, dynamic> ||
          !data.keys.any({
            ...UiProfile()._data.keys,
            'darkMode',
            'accentSeed',
            'highContrast'
          }.contains)) throw const FormatException('未找到界面设置');
      update(UiProfile.fromJson(data));
      return 'Celeste 已导入 ${data.length} 项设置';
    }
    dynamic unpack(dynamic v) {
      if (v is String &&
          (v.trimLeft().startsWith('{') || v.trimLeft().startsWith('[')))
        return jsonDecode(v);
      return v;
    }

    final style = unpack(root['style']);
    if (style is! Map) throw const FormatException('无效 style');
    final changes = <String, dynamic>{};
    dynamic find(dynamic obj, String key) {
      obj = unpack(obj);
      if (obj is Map && obj.containsKey(key)) return unpack(obj[key]);
      if (obj is Map && key.contains('.')) {
        final parts = key.split('.');
        for (int n = parts.length - 1; n > 0; n--) {
          final prefix = parts.take(n).join('.');
          if (obj.containsKey(prefix)) {
            final nested = find(obj[prefix], parts.skip(n).join('.'));
            if (nested != null) return nested;
          }
        }
      }
      if (obj is Map || obj is List) {
        for (final v in obj is Map ? obj.values : obj as List) {
          final value = find(v, key);
          if (value != null) return value;
        }
      }
      return null;
    }

    final a = style['a'],
        i = style['i'],
        d = find(style['d'], 'lyrics.appearance');
    final player = find(i, 'now.playing.page.configuration');
    final mode = find(a, 'dark.mode');
    if (['black', 'amoled', 'dark', 'light', 'system', 'auto'].contains(mode))
      changes['themeMode'] = mode == 'black'
          ? 'amoled'
          : mode == 'auto'
              ? 'system'
              : mode;
    final seed = find(a, 'theme.color.seed');
    final color = int.tryParse('$seed') ??
        int.tryParse('$seed'.replaceFirst('#', ''), radix: 16);
    if (color != null)
      changes.addAll({'colorSource': 'customSeed', 'seedColorValue': color});
    final contrast = find(a, 'theme.color.contrast');
    if (contrast != null)
      changes['contrastLevel'] = contrast == 'high' ||
              contrast == true ||
              (num.tryParse('$contrast') ?? 0) > 0
          ? 'high'
          : contrast == 'low'
              ? 'low'
              : 'normal';
    for (final (group, key, target) in [
      (a, 'theme.corner.size.custom', 'cornerRadius'),
      (player, 'cornerRadiusDp', 'miniBarCornerRadius'),
      (d, 'main.default.typography.size', 'lyricMainSize'),
      (d, 'lyrics.lyrics.spacing', 'lyricLineSpacing')
    ]) {
      final n = num.tryParse('${find(group, key)}');
      if (n != null) changes[target] = n;
    }
    for (final (group, key, target) in [
      (player, 'compact.layout.floating', 'miniBarFloating'),
      (player, 'cover.rotation', 'nowPlayingCoverRotate'),
      (d, 'lyrics.karaoke.enabled', 'lyricKaraoke'),
      (d, 'lyrics.center.text', 'lyricCentered')
    ]) {
      final value = find(group, key);
      if (value is bool) changes[target] = value;
      if (value == 'true' || value == 'false')
        changes[target] = value == 'true';
      if (value is Map && value['enabled'] is bool)
        changes[target] = value['enabled'];
    }
    final seek = find(player, 'seek.behavior.style');
    if (['basic', 'wave', 'waveform'].contains(seek))
      changes['seekBarStyle'] = seek;
    List<String> rows(String key) {
      final raw = find(i, key);
      return [
        for (final row in raw is List ? raw : '$raw'.split(','))
          if (rowId(row) case final String id) id
      ];
    }

    final order = rows('home.rows'), hidden = rows('home.rows.hidden');
    if (order.isNotEmpty || hidden.isNotEmpty) {
      final sections = {for (final s in profile.homeSections) s.id: s};
      changes['homeSections'] = [
        for (final id in {...order, ...sections.keys})
          sections[id]!.copyWith(visible: !hidden.contains(id)).toJson()
      ];
    }
    if (changes.isEmpty) throw const FormatException('没有可映射的 Symfonium 设置');
    update(profile.copyWith(changes));
    return 'Symfonium 已导入 ${changes.length} 项 · ${changes.keys.join('、')}';
  }

  static String? rowId(dynamic row) {
    final id = row is Map ? row['id'] ?? row['type'] ?? row['name'] : row;
    final k = '$id'.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    for (final s in defaultHomeSections) {
      if (k == s.id.toLowerCase()) return s.id;
    }
    if (k.contains('recentlyplayed') || k.contains('lastplayed'))
      return 'lastPlayed';
    if (k.contains('added') || k.contains('recent')) return 'recent';
    if (k.contains('artist')) return 'artists';
    if (k.contains('rediscover')) return 'rediscover';
    if (k.contains('continue') || k.contains('resume')) return 'continue';
    if (k.contains('track') || k.contains('song')) return 'tracks';
    if (k.contains('random')) return 'random';
    return null;
  }

  void reset() => update(UiProfile());
  void setDynamicSeed(Color? color) {
    dynamicCoverSeed = color;
    notifyListeners();
  }

  void setArtwork(String id, Map<String, dynamic>? value) {
    final all = profile.artworkOverrides;
    if (value == null) {
      all.remove(id);
    } else {
      all[id] = value;
    }
    patch({'artworkOverrides': all});
  }
}
