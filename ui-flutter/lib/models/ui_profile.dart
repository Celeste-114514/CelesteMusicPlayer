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
  final String id, title, style;
  final bool visible;
  const HomeSection(this.id, this.title,
      {this.visible = true, this.style = 'grid'});
  HomeSection copyWith({bool? visible, String? style}) => HomeSection(id, title,
      visible: visible ?? this.visible, style: style ?? this.style);
  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'visible': visible, 'style': style};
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
      ...json
    };
    void choice(String key, List<String> values) {
      if (!values.contains(d[key])) throw FormatException('无效选项：$key');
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
              visible: s['visible'], style: s['style'])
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
  UiProfile copyWith(Map<String, dynamic> changes) =>
      UiProfile.fromJson({...toJson(), ...changes});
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
          visible: s['visible'], style: s['style']))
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
  void importJson(String text) => update(UiProfile.decode(text));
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
