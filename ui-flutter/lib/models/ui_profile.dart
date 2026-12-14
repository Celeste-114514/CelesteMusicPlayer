import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

const generatedArtStyles = [
  'uappElevated',
  'classicQuad',
  'vinylFan',
  'minimalMono'
];
const nowPlayingStyles = [
  'appleMusic',
  'tidal',
  'samsungMusic',
  'stellarMaterial',
  'spotie',
  'qobuz'
];
const nowPlayingLyricsSides = ['right', 'left', 'hidden'];
const artistAvatarShapes = ['circle', 'roundedSquare', 'squircle', 'square'];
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
const nowPlayingBlocks = [
  'topBar',
  'titleBlock',
  'qualityCapsule',
  'seekBar',
  'mainControls',
  'volumeBar',
  'bottomBar',
  'extraText'
];
const nowPlayingBlockLabels = {
  'topBar': '顶栏来源信息',
  'titleBlock': '曲目标题与收藏',
  'qualityCapsule': '独立音质胶囊行',
  'seekBar': '进度波形与时间',
  'mainControls': '五键主播控排',
  'volumeBar': '常驻音量滑块',
  'bottomBar': '快捷功能工具栏',
  'extraText': '自定义副文本公式行'
};
const nowPlayingDeckStyles = [
  'none',
  'frostedCard',
  'doubleCapsule',
  'expressiveBlocks'
];
const nowPlayingCoverStyles = ['standard', 'vinylRecord', 'floating3D'];
const nowPlayingCoverOverlayPool = [
  'lyricsBtn',
  'qualityCorner',
  'favoriteCorner'
];
const nowPlayingCoverOverlayLabels = {
  'lyricsBtn': '左下歌词钮',
  'qualityCorner': '右上音质胶囊',
  'favoriteCorner': '右下收藏红心'
};
const nowPlayingActionPool = [
  'sleep',
  'output',
  'quality',
  'queue',
  'lyrics',
  'dsp',
  'volume',
  'favorite'
];
const nowPlayingActionLabels = {
  'sleep': '睡眠定时',
  'output': '音频输出',
  'quality': '音质详情',
  'queue': '播放队列',
  'lyrics': '实时歌词',
  'dsp': '音效处理',
  'volume': '音量控制',
  'favorite': '红心收藏'
};
const defaultNowPlayingHiddenBlocks = [
  'topBar',
  'qualityCapsule',
  'extraText',
  'volumeBar'
];
const defaultNowPlayingBottomSlots = [
  'sleep',
  'output',
  'quality',
  'queue',
  'lyrics',
  'dsp',
  'volume'
];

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
  static const List<String> auxWindowKeys = [
    'auxSurfaceMaterial',
    'auxOpacity',
    'auxFontScale',
    'auxAmbientCoverTint',
    'auxCornerRadius',
    'auxSeekBarStyle',
    'auxCoverRadiusPercent',
    'auxGlassHighlight',
    'auxAccentFollowCover',
    'auxTaskbarStyle',
    'auxTrayShowCover'
  ];
  static const Map<String, Map<String, dynamic>> auxWindowPresets = {
    'liquidGlass': {
      'auxSurfaceMaterial': 'liquidGlass',
      'auxOpacity': 90,
      'auxCornerRadius': 16,
      'auxGlassHighlight': 85,
      'auxAmbientCoverTint': true,
      'auxTaskbarStyle': 'capsule'
    },
    'frostedStudio': {
      'auxSurfaceMaterial': 'frosted',
      'auxOpacity': 94,
      'auxCornerRadius': 12,
      'auxGlassHighlight': 55,
      'auxAmbientCoverTint': true,
      'auxTaskbarStyle': 'compact'
    },
    'pureSolid': {
      'auxSurfaceMaterial': 'solid',
      'auxOpacity': 100,
      'auxCornerRadius': 10,
      'auxGlassHighlight': 25,
      'auxAmbientCoverTint': false,
      'auxTaskbarStyle': 'minimal'
    }
  };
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
      'autoCheckUpdates': true,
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
      'nowPlayingStyle': 'appleMusic',
      'nowPlayingLyricsSide': 'right',
      'artistAvatarShape': 'circle',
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
      'fontFamilyChoice': 'system',
      'nowPlayingBgStyle': 'aurora',
      'nowPlayingProtection': 'none',
      'nowPlayingProtectionOpacity': 35,
      'miniBarMarginH': 10,
      'miniBarProgressStyle': 'fill',
      'nowPlayingPaneLayout': 'twoPaneSwitch',
      'nowPlayingLeftPanePercent': 48,
      'nowPlayingBlockOrder': [...nowPlayingBlocks],
      'nowPlayingHiddenBlocks': [...defaultNowPlayingHiddenBlocks],
      'mainControlButtonStyle': 'circleAccent',
      'qualityCapsulePill': false,
      'qualityBadgeTemplate': '',
      'topBarTitleTemplate': '正在播放 · %album%',
      'nowPlayingBottomSlots': [...defaultNowPlayingBottomSlots],
      'nowPlayingDeckStyle': 'none',
      'nowPlayingCoverStyle': 'standard',
      'nowPlayingCoverOverlays': ['lyricsBtn'],
      'nowPlayingTextAlign': 'start',
      'nowPlayingTitleScale': 1.0,
      'nowPlayingShowTitlePrefixBadge': true,
      'nowPlayingExtraTextTemplate': '%album%{ • %year%}',
      'nowPlayingSeekReflection': false,
      'nowPlayingTimeInline': false,
      'nowPlayingBottomBarCapsule': false,
      'glassStyle': 'balanced',
      'glassBlurIntensity': 55,
      'glassTintOpacity': 45,
      'glassHighlight': 75,
      'auxSurfaceMaterial': 'follow',
      'auxOpacity': 94,
      'auxFontScale': 100,
      'auxAmbientCoverTint': true,
      'auxCornerRadius': 14,
      'auxSeekBarStyle': 'follow',
      'auxCoverRadiusPercent': 14,
      'auxGlassHighlight': 75,
      'auxAccentFollowCover': true,
      'auxTaskbarStyle': 'compact',
      'auxTrayShowCover': true,
      'sortPreferences': <String, dynamic>{},
      if (json['nowPlayingDiscStyle'] == 'square') ...{
        if (!json.containsKey('nowPlayingCoverRotate'))
          'nowPlayingCoverRotate': false,
        if (!json.containsKey('nowPlayingCoverRadius'))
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
    // 兼容旧存档：已删除的「自由积木」平滑迁移到 Qobuz 专属风格。
    if (d['nowPlayingStyle'] == 'custom') d['nowPlayingStyle'] = 'qobuz';
    void choice(String key, List<String> values) {
      if (!values.contains(d[key])) throw FormatException('无效选项：$key');
    }

    d.remove('darkMode');
    d.remove('accentSeed');
    d.remove('highContrast');
    choice('seekBarStyle', ['basic', 'thickCapsule', 'wave', 'waveform']);
    choice('miniBarLayout', ['pcStandard', 'topProgress', 'symfoniumCompact']);
    choice('libraryCardDensity', ['compact', 'standard', 'comfortable']);
    choice('glassStyle', ['clear', 'balanced', 'frosted']);
    choice('auxSurfaceMaterial', ['follow', 'solid', 'frosted', 'liquidGlass']);
    choice('auxSeekBarStyle',
        ['follow', 'basic', 'thickCapsule', 'wave', 'waveform']);
    choice('auxTaskbarStyle', ['compact', 'capsule', 'minimal']);
    if (d['auxAmbientCoverTint'] is! bool) {
      throw const FormatException('无效开关：auxAmbientCoverTint');
    }
    for (final e in {
      'cornerRadius': (4, 20),
      'miniBarCornerRadius': (4, 64),
      'miniBarMarginH': (0, 180),
      'nowPlayingProtectionOpacity': (0, 90),
      'nowPlayingLeftPanePercent': (35, 58),
      'nowPlayingCoverRadius': (0, 50),
      'nowPlayingBgBlur': (0, 100),
      'detailTwoPaneHeaderPercent': (30, 48),
      'lyricMainSize': (18, 38),
      'lyricTranslationSize': (12, 24),
      'lyricLineSpacing': (8, 40),
      'nowPlayingTitleScale': (0.85, 1.35),
      'glassBlurIntensity': (0, 100),
      'glassTintOpacity': (10, 90),
      'glassHighlight': (0, 100),
      'auxOpacity': (65, 100),
      'auxFontScale': (85, 125),
      'auxCornerRadius': (4, 24),
      'auxCoverRadiusPercent': (0, 50),
      'auxGlassHighlight': (0, 100)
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
    choice('nowPlayingStyle', nowPlayingStyles);
    choice('nowPlayingLyricsSide', nowPlayingLyricsSides);
    choice('artistAvatarShape', artistAvatarShapes);
    choice('generatedArtStyle', generatedArtStyles);
    choice('fontFamilyChoice', ['system', 'sans', 'geometric', 'mono']);
    choice('nowPlayingBgStyle', [
      'aurora',
      'pureBlack',
      'topGradient',
      'coverBlur',
      'glow',
      'flatAccent'
    ]);
    choice('nowPlayingProtection',
        ['none', 'solid', 'verticalBottom', 'verticalTop']);
    choice('miniBarProgressStyle', ['fill', 'bottomLine', 'topLine', 'none']);
    choice('nowPlayingPaneLayout',
        ['twoPaneSwitch', 'threePaneStudio', 'centeredStack', 'splitReversed']);
    choice('mainControlButtonStyle', [
      'circleAccent',
      'whiteContrast',
      'm3Expressive',
      'roundedOutline',
      'minimalFlat'
    ]);
    choice('nowPlayingDeckStyle', nowPlayingDeckStyles);
    choice('nowPlayingCoverStyle', nowPlayingCoverStyles);
    choice('nowPlayingTextAlign', ['start', 'center']);
    for (final key in [
      'qualityBadgeTemplate',
      'topBarTitleTemplate',
      'nowPlayingExtraTextTemplate'
    ]) {
      if (d[key] is! String) throw FormatException('无效模板：$key');
    }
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
      'autoCheckUpdates',
      'showHero',
      'showStats',
      'centerGridText',
      'showItemCounts',
      'detailDynamicColor',
      'qualityCapsulePill',
      'nowPlayingShowTitlePrefixBadge',
      'nowPlayingSeekReflection',
      'nowPlayingTimeInline',
      'nowPlayingBottomBarCapsule',
      'auxAccentFollowCover',
      'auxTrayShowCover'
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
    final blockOrder = <String>[];
    for (final id in d['nowPlayingBlockOrder'] as List) {
      if (id is String &&
          nowPlayingBlocks.contains(id) &&
          !blockOrder.contains(id)) blockOrder.add(id);
    }
    for (final id in nowPlayingBlocks) {
      if (!blockOrder.contains(id)) blockOrder.add(id);
    }
    d['nowPlayingBlockOrder'] = blockOrder;
    final hiddenBlocks = <String>[];
    for (final id in d['nowPlayingHiddenBlocks'] as List) {
      if (id is String &&
          nowPlayingBlocks.contains(id) &&
          id != 'mainControls' &&
          id != 'titleBlock' &&
          !hiddenBlocks.contains(id)) hiddenBlocks.add(id);
    }
    d['nowPlayingHiddenBlocks'] = hiddenBlocks;
    final bottomSlots = <String>[];
    for (final id in d['nowPlayingBottomSlots'] as List) {
      if (id is String &&
          nowPlayingActionPool.contains(id) &&
          !bottomSlots.contains(id)) bottomSlots.add(id);
    }
    d['nowPlayingBottomSlots'] = bottomSlots;
    final coverOverlays = <String>[];
    for (final id in d['nowPlayingCoverOverlays'] as List) {
      if (id is String &&
          nowPlayingCoverOverlayPool.contains(id) &&
          !coverOverlays.contains(id)) coverOverlays.add(id);
    }
    d['nowPlayingCoverOverlays'] = coverOverlays;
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
    final sortPreferences = <String, dynamic>{};
    final rawSortPreferences = d['sortPreferences'];
    if (rawSortPreferences is Map) {
      for (final entry in rawSortPreferences.entries) {
        final scope = entry.key;
        final value = entry.value;
        if (scope is! String || scope.trim().isEmpty || value is! Map) continue;
        final field = value['field'];
        final asc = value['asc'];
        if (field is! String || field.trim().isEmpty || asc is! bool) continue;
        sortPreferences[scope] = {'field': field, 'asc': asc};
      }
    }
    d['sortPreferences'] = sortPreferences;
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
  bool get autoCheckUpdates => _data['autoCheckUpdates'];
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
  String get fontFamilyChoice => _data['fontFamilyChoice'];
  String get nowPlayingBgStyle => _data['nowPlayingBgStyle'];
  String get nowPlayingProtection => _data['nowPlayingProtection'];
  double get nowPlayingProtectionOpacity =>
      (_data['nowPlayingProtectionOpacity'] as num).toDouble();
  double get miniBarMarginH => (_data['miniBarMarginH'] as num).toDouble();
  String get miniBarProgressStyle => _data['miniBarProgressStyle'];
  String get nowPlayingPaneLayout => _data['nowPlayingPaneLayout'];
  double get nowPlayingLeftPanePercent =>
      (_data['nowPlayingLeftPanePercent'] as num).toDouble();
  List<String> get nowPlayingBlockOrder =>
      List<String>.unmodifiable(_data['nowPlayingBlockOrder']);
  List<String> get nowPlayingHiddenBlocks =>
      List<String>.unmodifiable(_data['nowPlayingHiddenBlocks']);
  List<String> get nowPlayingVisibleBlocks => [
        for (final id in nowPlayingBlockOrder)
          if (!nowPlayingHiddenBlocks.contains(id)) id
      ];
  String get mainControlButtonStyle => _data['mainControlButtonStyle'];
  bool get qualityCapsulePill => _data['qualityCapsulePill'];
  String get qualityBadgeTemplate => _data['qualityBadgeTemplate'];
  String get topBarTitleTemplate => _data['topBarTitleTemplate'];
  List<String> get nowPlayingBottomSlots =>
      List<String>.unmodifiable(_data['nowPlayingBottomSlots']);
  String get nowPlayingDeckStyle => _data['nowPlayingDeckStyle'];
  String get nowPlayingCoverStyle => _data['nowPlayingCoverStyle'];
  String get nowPlayingStyle => _data['nowPlayingStyle'];
  String get nowPlayingLyricsSide => _data['nowPlayingLyricsSide'];
  String get artistAvatarShape => _data['artistAvatarShape'];
  List<String> get nowPlayingCoverOverlays =>
      List<String>.unmodifiable(_data['nowPlayingCoverOverlays']);
  String get nowPlayingTextAlign => _data['nowPlayingTextAlign'];
  double get nowPlayingTitleScale =>
      (_data['nowPlayingTitleScale'] as num).toDouble();
  bool get nowPlayingShowTitlePrefixBadge =>
      _data['nowPlayingShowTitlePrefixBadge'];
  String get nowPlayingExtraTextTemplate =>
      _data['nowPlayingExtraTextTemplate'];
  bool get nowPlayingSeekReflection => _data['nowPlayingSeekReflection'];
  bool get nowPlayingTimeInline => _data['nowPlayingTimeInline'];
  bool get nowPlayingBottomBarCapsule => _data['nowPlayingBottomBarCapsule'];
  String get glassStyle => _data['glassStyle'];
  double get glassBlurIntensity =>
      (_data['glassBlurIntensity'] as num).toDouble();
  double get glassTintOpacity => (_data['glassTintOpacity'] as num).toDouble();
  double get glassHighlight => (_data['glassHighlight'] as num).toDouble();
  String get auxSurfaceMaterial => _data['auxSurfaceMaterial'];
  double get auxOpacity => (_data['auxOpacity'] as num).toDouble();
  double get auxFontScale => (_data['auxFontScale'] as num).toDouble();
  bool get auxAmbientCoverTint => _data['auxAmbientCoverTint'];
  double get auxCornerRadius => (_data['auxCornerRadius'] as num).toDouble();
  String get auxSeekBarStyle => _data['auxSeekBarStyle'];
  double get auxCoverRadiusPercent =>
      (_data['auxCoverRadiusPercent'] as num).toDouble();
  double get auxGlassHighlight =>
      (_data['auxGlassHighlight'] as num).toDouble();
  bool get auxAccentFollowCover => _data['auxAccentFollowCover'];
  String get auxTaskbarStyle => _data['auxTaskbarStyle'];
  bool get auxTrayShowCover => _data['auxTrayShowCover'];
  Map<String, dynamic> get sortPreferences => {
        for (final entry in (_data['sortPreferences'] as Map).entries)
          entry.key as String: Map<String, dynamic>.from(entry.value as Map)
      };
  String get resolvedAuxSurfaceMaterial =>
      auxSurfaceMaterial == 'follow' ? surfaceMaterial : auxSurfaceMaterial;
  String get resolvedAuxSeekBarStyle =>
      auxSeekBarStyle == 'follow' ? seekBarStyle : auxSeekBarStyle;
  ThemeLayerView get themeLayer => ThemeLayerView(this);
  MaterialLayerView get materialLayer => MaterialLayerView(this);
  ShellLayerView get shellLayer => ShellLayerView(this);
  LayoutOrderLayerView get layoutLayer => LayoutOrderLayerView(this);
  SlotLayerView get slotLayer => SlotLayerView(this);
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
  Map<String, dynamic> toAuxJson() =>
      {for (final key in auxWindowKeys) key: _data[key]};
  String toAuxExportJson({String name = 'Celeste 零散窗口样式'}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': 'celeste-aux-style',
        'version': 1,
        'name': name,
        'auxStyle': toAuxJson()
      });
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
        },
        'auxStyle': toAuxJson()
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

/// 1F · 全局底盘层只读视图：主题、配色、字体与全局几何。
class ThemeLayerView {
  final UiProfile _p;
  const ThemeLayerView(this._p);
  String get themeMode => _p.themeMode;
  String get colorSource => _p.colorSource;
  int get seedColorValue => _p.seedColorValue;
  String get paletteStyle => _p.paletteStyle;
  String get contrastLevel => _p.contrastLevel;
  String get fontFamilyChoice => _p.fontFamilyChoice;
  double get cornerRadius => _p.cornerRadius;
  double get motionSpeed => _p.motionSpeed;
  bool get reducedMotion => _p.reducedMotion;
}

/// 2F · 材质与保护罩层只读视图：表面材质、播放页背景与可读性遮罩。
class MaterialLayerView {
  final UiProfile _p;
  const MaterialLayerView(this._p);
  String get surfaceMaterial => _p.surfaceMaterial;
  String get nowPlayingBgStyle => _p.nowPlayingBgStyle;
  String get nowPlayingProtection => _p.nowPlayingProtection;
  double get nowPlayingProtectionOpacity => _p.nowPlayingProtectionOpacity;
  double get nowPlayingBgBlur => _p.nowPlayingBgBlur;
  bool get dynamicNowPlayingColor => _p.dynamicNowPlayingColor;
  String get nowPlayingDeckStyle => _p.nowPlayingDeckStyle;
}

/// 3F · 窗口与导航骨架层只读视图：迷你底栏几何与播放页分舱。
class ShellLayerView {
  final UiProfile _p;
  const ShellLayerView(this._p);
  String get miniBarLayout => _p.miniBarLayout;
  bool get miniBarFloating => _p.miniBarFloating;
  double get miniBarCornerRadius => _p.miniBarCornerRadius;
  double get miniBarMarginH => _p.miniBarMarginH;
  String get miniBarProgressStyle => _p.miniBarProgressStyle;
  bool get navOnRight => _p.navOnRight;
  List<String> get navItems => _p.navItems;
  String get nowPlayingPaneLayout => _p.nowPlayingPaneLayout;
  double get nowPlayingLeftPanePercent => _p.nowPlayingLeftPanePercent;
  String get artistAvatarShape => _p.artistAvatarShape;
}

/// 4F · 楼层积木排队层只读视图：播放页积木顺序与显隐。
class LayoutOrderLayerView {
  final UiProfile _p;
  const LayoutOrderLayerView(this._p);
  List<String> get blockOrder => _p.nowPlayingBlockOrder;
  List<String> get hiddenBlocks => _p.nowPlayingHiddenBlocks;
  List<String> get visibleBlocks => _p.nowPlayingVisibleBlocks;
  List<HomeSection> get homeSections => _p.homeSections;
  String get nowPlayingTextAlign => _p.nowPlayingTextAlign;
  double get nowPlayingTitleScale => _p.nowPlayingTitleScale;
  String get nowPlayingStyle => _p.nowPlayingStyle;
  String get nowPlayingLyricsSide => _p.nowPlayingLyricsSide;
}

/// 5F · 原子插槽与动态公式层只读视图：主按钮外壳、音质模板与底栏工具槽。
class SlotLayerView {
  final UiProfile _p;
  const SlotLayerView(this._p);
  String get mainControlButtonStyle => _p.mainControlButtonStyle;
  bool get qualityCapsulePill => _p.qualityCapsulePill;
  String get qualityBadgeTemplate => _p.qualityBadgeTemplate;
  String get topBarTitleTemplate => _p.topBarTitleTemplate;
  List<String> get bottomSlots => _p.nowPlayingBottomSlots;
  bool get showAudioQualityBadge => _p.showAudioQualityBadge;
  String get nowPlayingCoverStyle => _p.nowPlayingCoverStyle;
  List<String> get nowPlayingCoverOverlays => _p.nowPlayingCoverOverlays;
  bool get nowPlayingShowTitlePrefixBadge => _p.nowPlayingShowTitlePrefixBadge;
  String get nowPlayingExtraTextTemplate => _p.nowPlayingExtraTextTemplate;
  bool get nowPlayingSeekReflection => _p.nowPlayingSeekReflection;
  bool get nowPlayingTimeInline => _p.nowPlayingTimeInline;
  bool get nowPlayingBottomBarCapsule => _p.nowPlayingBottomBarCapsule;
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
      name: 'Qobuz 风格 · 录音室磨砂',
      subtitle: 'Qobuz 风格 · 深灰磨砂与居中大号歌词',
      previewColor: const Color(0xffe2e8f0),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'qobuz',
        'dynamicNowPlayingColor': true,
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
        'lyricLineSpacing': 30,
        'fontFamilyChoice': 'geometric',
        'nowPlayingBgStyle': 'flatAccent',
        'nowPlayingProtection': 'solid',
        'nowPlayingProtectionOpacity': 40,
        'nowPlayingCoverRadius': 3,
        'nowPlayingCoverRotate': false,
        'mainControlButtonStyle': 'roundedOutline',
        'miniBarCornerRadius': 8,
        'miniBarProgressStyle': 'bottomLine',
        'nowPlayingDeckStyle': 'frostedCard',
        'nowPlayingTextAlign': 'center',
        'nowPlayingShowTitlePrefixBadge': false,
        'nowPlayingTimeInline': true,
        'nowPlayingBottomBarCapsule': true,
        'qualityCapsulePill': true,
        'nowPlayingBlockOrder': [
          'topBar',
          'titleBlock',
          'qualityCapsule',
          'seekBar',
          'mainControls',
          'volumeBar',
          'bottomBar',
          'extraText'
        ],
        'nowPlayingHiddenBlocks': ['extraText']
      })),
  BuiltInThemePreset(
      id: 'deepSeaCapsule',
      name: 'Symphi 风格 · 深海双胶囊',
      subtitle: 'Symphi 风格 · AMOLED 纯黑与双胶囊波浪进度',
      previewColor: const Color(0xffff6600),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'appleMusic',
        'themeMode': 'amoled',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffff6600,
        'dynamicNowPlayingColor': true,
        'miniBarLayout': 'symfoniumCompact',
        'miniBarFloating': true,
        'seekBarStyle': 'wave',
        'lyricLineSpacing': 27,
        'nowPlayingBgStyle': 'pureBlack',
        'nowPlayingProtection': 'solid',
        'nowPlayingProtectionOpacity': 47,
        'nowPlayingCoverRadius': 6,
        'nowPlayingCoverRotate': false,
        'miniBarMarginH': 96,
        'miniBarCornerRadius': 30,
        'qualityCapsulePill': true,
        'nowPlayingDeckStyle': 'doubleCapsule',
        'nowPlayingShowTitlePrefixBadge': false,
        'nowPlayingCoverOverlays': ['lyricsBtn', 'qualityCorner'],
        'nowPlayingExtraTextTemplate': '正在播放专辑 · %album%',
        'qualityBadgeTemplate':
            '{%|format.bitdepth>"16"%Hi-Res Lossless · %format.codec% (%format.bitdepth%-bit/%format.samplerate%kHz)}{%|format.bitdepth<="16"%CD Lossless · %format.codec%}',
        'nowPlayingBlockOrder': [
          'qualityCapsule',
          'titleBlock',
          'extraText',
          'seekBar',
          'mainControls',
          'bottomBar',
          'topBar',
          'volumeBar'
        ],
        'nowPlayingHiddenBlocks': ['topBar', 'volumeBar']
      })),
  BuiltInThemePreset(
      id: 'emeraldContrast',
      name: 'Spotie 风格 · 翡翠高对比',
      subtitle: 'Spotie / Spotify 风格 · 亮绿歌名与方圆播放键',
      previewColor: const Color(0xff00ff99),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'spotie',
        'dynamicNowPlayingColor': true,
        'nowPlayingLyricsSide': 'right',
        'themeMode': 'dark',
        'colorSource': 'customSeed',
        'seedColorValue': 0xff00ff99,
        'contrastLevel': 'high',
        'miniBarLayout': 'pcStandard',
        'seekBarStyle': 'basic',
        'lyricCentered': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 18,
        'fontFamilyChoice': 'sans',
        'paletteStyle': 'neutral',
        'nowPlayingBgStyle': 'topGradient',
        'nowPlayingProtection': 'verticalBottom',
        'nowPlayingProtectionOpacity': 55,
        'nowPlayingCoverRadius': 4,
        'nowPlayingCoverRotate': false,
        'miniBarMarginH': 48,
        'miniBarCornerRadius': 30,
        'nowPlayingDeckStyle': 'none',
        'nowPlayingTextAlign': 'start',
        'nowPlayingShowTitlePrefixBadge': false,
        'mainControlButtonStyle': 'whiteContrast',
        'nowPlayingCoverOverlays': ['lyricsBtn', 'favoriteCorner']
      })),
  BuiltInThemePreset(
      id: 'crimsonImmersive',
      name: 'Apple Music 风格 · 绯红沉浸',
      subtitle: 'Apple Music 风格 · 绯红磨砂与浮动封面',
      previewColor: const Color(0xffe22728),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'appleMusic',
        'dynamicNowPlayingColor': true,
        'themeMode': 'dark',
        'colorSource': 'customSeed',
        'seedColorValue': 0xffe22728,
        'surfaceMaterial': 'frosted',
        'cornerRadius': 14,
        'miniBarLayout': 'topProgress',
        'lyricCentered': false,
        'lyricBold': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 25,
        'fontFamilyChoice': 'sans',
        'nowPlayingBgStyle': 'coverBlur',
        'nowPlayingProtection': 'solid',
        'nowPlayingProtectionOpacity': 28,
        'nowPlayingCoverRadius': 10,
        'nowPlayingCoverRotate': false,
        'miniBarFloating': false,
        'mainControlButtonStyle': 'minimalFlat',
        'miniBarCornerRadius': 14,
        'nowPlayingCoverStyle': 'floating3D',
        'nowPlayingShowTitlePrefixBadge': false,
        'nowPlayingTitleScale': 1.18,
        'nowPlayingHiddenBlocks': ['topBar', 'qualityCapsule', 'extraText']
      })),
  BuiltInThemePreset(
      id: 'stellarWaveform',
      name: 'Stellar Material 风格 · 星曜波形',
      subtitle: 'Stellar Material 风格 · 横屏波形与 M3 非对称大播控',
      previewColor: const Color(0xffff3300),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'stellarMaterial',
        'nowPlayingLyricsSide': 'right',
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
        'lyricLineSpacing': 25,
        'fontFamilyChoice': 'sans',
        'nowPlayingBgStyle': 'flatAccent',
        'nowPlayingProtection': 'verticalBottom',
        'nowPlayingProtectionOpacity': 75,
        'nowPlayingCoverRadius': 6,
        'nowPlayingCoverRotate': false,
        'miniBarMarginH': 100,
        'miniBarCornerRadius': 32,
        'miniBarProgressStyle': 'none',
        'nowPlayingPaneLayout': 'threePaneStudio',
        'nowPlayingDeckStyle': 'expressiveBlocks',
        'nowPlayingSeekReflection': true,
        'mainControlButtonStyle': 'm3Expressive',
        'nowPlayingShowTitlePrefixBadge': false,
        'nowPlayingBlockOrder': [
          'titleBlock',
          'seekBar',
          'bottomBar',
          'volumeBar',
          'mainControls',
          'topBar',
          'qualityCapsule',
          'extraText'
        ],
        'nowPlayingHiddenBlocks': ['topBar', 'qualityCapsule', 'extraText']
      })),
  BuiltInThemePreset(
      id: 'ultraBlackHalo',
      name: 'Samsung Music 风格 · 极黑光晕',
      subtitle: 'Samsung Music 风格 · 左侧歌词与右侧圆角封面',
      previewColor: const Color(0xff8ab4f8),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'samsungMusic',
        'dynamicNowPlayingColor': true,
        'nowPlayingLyricsSide': 'left',
        'themeMode': 'amoled',
        'contrastLevel': 'high',
        'cornerRadius': 14,
        'nowPlayingBgBlur': 100,
        'seekBarStyle': 'basic',
        'lyricMainSize': 21,
        'lyricCentered': true,
        'lyricKaraoke': true,
        'lyricLineSpacing': 10,
        'nowPlayingBgStyle': 'glow',
        'nowPlayingProtection': 'verticalTop',
        'nowPlayingProtectionOpacity': 35,
        'nowPlayingCoverRadius': 16,
        'nowPlayingCoverRotate': false,
        'miniBarMarginH': 0,
        'miniBarCornerRadius': 20,
        'miniBarProgressStyle': 'none',
        'nowPlayingPaneLayout': 'centeredStack',
        'nowPlayingTextAlign': 'center',
        'nowPlayingTimeInline': true,
        'nowPlayingShowTitlePrefixBadge': false,
        'nowPlayingBlockOrder': [
          'titleBlock',
          'bottomBar',
          'seekBar',
          'mainControls',
          'topBar',
          'volumeBar',
          'qualityCapsule',
          'extraText'
        ],
        'nowPlayingHiddenBlocks': [
          'topBar',
          'volumeBar',
          'qualityCapsule',
          'extraText'
        ]
      })),
  BuiltInThemePreset(
      id: 'pureBlackHiFi',
      name: 'TIDAL 风格 · 纯黑 HiFi',
      subtitle: 'TIDAL 风格 · 大方封面底栏播控与左右歌词',
      previewColor: const Color(0xffffffff),
      profile: UiProfile().copyWith({
        'nowPlayingStyle': 'tidal',
        'dynamicNowPlayingColor': true,
        'nowPlayingLyricsSide': 'right',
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
        'lyricLineSpacing': 33,
        'fontFamilyChoice': 'sans',
        'nowPlayingBgStyle': 'flatAccent',
        'nowPlayingProtection': 'none',
        'nowPlayingCoverRadius': 1,
        'nowPlayingCoverRotate': false,
        'mainControlButtonStyle': 'whiteContrast',
        'nowPlayingTitleScale': 1.22,
        'nowPlayingShowTitlePrefixBadge': false,
        'miniBarMarginH': 40,
        'miniBarCornerRadius': 10,
        'miniBarProgressStyle': 'none',
        'qualityCapsulePill': true,
        'qualityBadgeTemplate':
            'MAX · %format.codec% %format.bitdepth%-bit/%format.samplerate%kHz',
        'nowPlayingBlockOrder': [
          'titleBlock',
          'qualityCapsule',
          'seekBar',
          'mainControls',
          'bottomBar',
          'topBar',
          'volumeBar',
          'extraText'
        ],
        'nowPlayingHiddenBlocks': ['topBar', 'volumeBar', 'extraText']
      }))
];

/// 「Celeste 默认」还原项：一键回到出厂深蓝 Material 3 外观。
final BuiltInThemePreset celesteDefaultPreset = BuiltInThemePreset(
    id: 'celesteDefault',
    name: 'Celeste 默认 · Apple Music 风格',
    subtitle: 'Apple Music 风格 · 经典沉浸双栏',
    previewColor: const Color(0xff5b8cff),
    profile: UiProfile());

class UiProfileController extends ChangeNotifier {
  static UiProfileController instance = UiProfileController();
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
  ({String field, bool asc}) getSort(String scope, String defaultField,
      {bool defaultAsc = true}) {
    final raw = profile.sortPreferences[scope];
    if (raw is Map) {
      final field = raw['field'];
      final asc = raw['asc'];
      if (field is String && field.isNotEmpty && asc is bool)
        return (field: field, asc: asc);
    }
    return (field: defaultField, asc: defaultAsc);
  }

  void setSort(String scope, String field, bool asc) {
    final next = profile.sortPreferences;
    next[scope] = {'field': field, 'asc': asc};
    patch({'sortPreferences': next});
  }

  void importJson(String text) => importFromJson(text);
  String importFromJson(String raw) {
    final root = jsonDecode(raw);
    if (root is! Map<String, dynamic>)
      throw const FormatException('需要 JSON 对象');
    if (root['format'] == 'celeste-aux-style') {
      if (root['version'] != 1) throw const FormatException('不支持的零散窗口样式版本');
      final aux = root['auxStyle'];
      if (aux is! Map) throw const FormatException('未找到零散窗口样式');
      final changes = <String, dynamic>{};
      for (final key in UiProfile.auxWindowKeys) {
        if (aux.containsKey(key)) changes[key] = aux[key];
      }
      patch(changes);
      return '已导入零散窗口样式（更新了 ${changes.length} 项设置，主界面外观保持不变）';
    }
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
        try {
          return jsonDecode(v);
        } catch (_) {
          return v;
        }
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
    const modeMap = {
      'on': 'dark',
      'dark': 'dark',
      'off': 'light',
      'light': 'light',
      'black': 'amoled',
      'amoled': 'amoled',
      'auto_black': 'amoled',
      'auto': 'system',
      'system': 'system'
    };
    if (modeMap.containsKey(mode)) changes['themeMode'] = modeMap[mode];
    final seed = find(a, 'theme.color.seed');
    final color = int.tryParse('$seed') ??
        int.tryParse('$seed'.replaceFirst('#', ''), radix: 16);
    if (color != null)
      changes.addAll({'colorSource': 'customSeed', 'seedColorValue': color});
    final contrast = find(a, 'theme.color.contrast');
    if (contrast != null)
      changes['contrastLevel'] = contrast == 'high' ||
              contrast == 'very.high' ||
              contrast == true ||
              (num.tryParse('$contrast') ?? 0) > 0
          ? 'high'
          : contrast == 'low'
              ? 'low'
              : 'normal';
    final palette = find(a, 'theme.color.palette');
    const paletteMap = {
      'monochrome': 'monochrome',
      'neutral': 'neutral',
      'vibrant': 'vibrant',
      'expressive': 'expressive',
      'tonalspot': 'tonalSpot',
      'fidelity': 'tonalSpot'
    };
    final paletteKey = '$palette'.toLowerCase();
    if (paletteMap.containsKey(paletteKey))
      changes['paletteStyle'] = paletteMap[paletteKey];
    final npColorStyle = find(a, 'theme.color.now.playing.style');
    if (npColorStyle == 'dominant' || npColorStyle == 'vibrant')
      changes['dynamicNowPlayingColor'] = true;
    final typography =
        '${find(a, 'typography')} ${find(a, 'typography.custom')}';
    if (typography.contains('Outfit')) {
      changes['fontFamilyChoice'] = 'geometric';
    } else if (typography.contains('Inter') ||
        typography.contains('IBM Plex')) {
      changes['fontFamilyChoice'] = 'sans';
    } else if (typography.contains('Mono')) {
      changes['fontFamilyChoice'] = 'mono';
    }
    for (final (group, key, target) in [
      (a, 'theme.corner.size.custom', 'cornerRadius'),
      (player, 'cornerRadiusDp', 'miniBarCornerRadius'),
      (d, 'main.default.typography.size', 'lyricMainSize'),
      (d, 'lyrics.lyrics.spacing', 'lyricLineSpacing')
    ]) {
      final n = num.tryParse('${find(group, key)}');
      if (n != null) changes[target] = n;
    }
    if (!changes.containsKey('cornerRadius')) {
      const cornerEnum = {1: 6, 2: 12, 3: 16};
      final legacy = num.tryParse('${find(a, 'theme.corner.size')}');
      if (legacy != null && cornerEnum.containsKey(legacy.toInt()))
        changes['cornerRadius'] = cornerEnum[legacy.toInt()];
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
    final effect = find(style['d'], 'top.bar.background.effect') ??
        find(style['d'], 'navigation.background.effect');
    if (effect is Map) {
      const materialMap = {
        'GLASS': 'liquidGlass',
        'BLUR': 'frosted',
        'SOLID': 'solid'
      };
      if (materialMap.containsKey(effect['kind']))
        changes['surfaceMaterial'] = materialMap[effect['kind']];
    }
    final portrait = player is Map ? unpack(player['portrait']) : null;
    final legacyPortrait =
        player is Map ? unpack(player['portraitConfiguration']) : null;
    final compact = player is Map ? unpack(player['compact']) : null;
    final legacyCompact =
        player is Map ? unpack(player['compactConfiguration']) : null;
    if (portrait is Map) {
      final bg = unpack(portrait['background']);
      if (bg is Map) {
        const bgMap = {'flat': 'flatAccent', 'glow': 'glow'};
        if (bgMap.containsKey(bg['style']))
          changes['nowPlayingBgStyle'] = bgMap[bg['style']];
        const protectionMap = {
          'solid': 'solid',
          'vertical-bottom': 'verticalBottom',
          'vertical-top': 'verticalTop',
          'none': 'none'
        };
        if (protectionMap.containsKey(bg['protection']))
          changes['nowPlayingProtection'] = protectionMap[bg['protection']];
        final opacity = num.tryParse('${bg['protectionTransparencyPercent']}');
        if (opacity != null)
          changes['nowPlayingProtectionOpacity'] = opacity.clamp(0, 90);
      }
    }
    if (legacyPortrait is Map) {
      final bgStyle = legacyPortrait['backgroundStyle'];
      if (bgStyle == 11 || bgStyle == 12)
        changes['nowPlayingBgStyle'] = 'coverBlur';
      final protection = legacyPortrait['backgroundProtection'];
      if (protection is num)
        changes['nowPlayingProtection'] = protection > 0 ? 'solid' : 'none';
      final opacity =
          num.tryParse('${legacyPortrait['backgroundProtectionTransparency']}');
      if (opacity != null)
        changes['nowPlayingProtectionOpacity'] = opacity.clamp(0, 90);
    }
    final compactLayout = compact is Map ? unpack(compact['layout']) : null;
    final margins = compactLayout is Map
        ? unpack(compactLayout['margins'])
        : legacyCompact is Map
            ? unpack(legacyCompact['playerMargins'])
            : null;
    final horizontal = margins is Map
        ? num.tryParse('${margins['horizontalDp'] ?? margins['horizontal']}')
        : null;
    if (horizontal != null)
      changes['miniBarMarginH'] = (horizontal * 1.6).clamp(0, 180);
    final compactCorner = compactLayout is Map
        ? num.tryParse('${compactLayout['cornerRadiusDp']}')
        : legacyCompact is Map
            ? num.tryParse('${legacyCompact['playerCornerRadius']}')
            : null;
    if (compactCorner != null)
      changes['miniBarCornerRadius'] = compactCorner.clamp(4, 64);
    final floating = compactLayout is Map
        ? compactLayout['floating']
        : legacyCompact is Map
            ? legacyCompact['floating']
            : null;
    if (floating is bool) changes['miniBarFloating'] = floating;
    if (compact is Map) {
      final progress = unpack(compact['progress']);
      const progressMap = {
        'fill': 'fill',
        'top': 'topLine',
        'bottom': 'bottomLine',
        'disabled': 'none'
      };
      if (progress is Map && progressMap.containsKey(progress['style']))
        changes['miniBarProgressStyle'] = progressMap[progress['style']];
    } else if (legacyCompact is Map && legacyCompact['progressStyle'] == 3) {
      changes['miniBarProgressStyle'] = 'none';
    }
    String? qualitySlotId;
    var qualityTemplate = '';
    if (portrait is Map) {
      final controls = unpack(portrait['controls']);
      final layout = controls is Map ? unpack(controls['layout']) : null;
      final blockOrder = layout is Map ? layout['order'] : null;
      final textSlots = controls is Map && controls['textSlots'] is List
          ? controls['textSlots'] as List
          : const [];
      for (final raw in textSlots) {
        final encoded = jsonEncode(raw);
        if (encoded.contains('format.') &&
            encoded.contains('"treatment":"filled')) {
          final slot = unpack(raw);
          final text = slot is Map ? unpack(slot['text']) : null;
          final content = text is Map ? unpack(text['content']) : null;
          qualitySlotId = slot is Map ? '${slot['identity']}' : null;
          qualityTemplate =
              content is Map ? '${content['customText'] ?? ''}' : '';
          break;
        }
      }
      if (blockOrder is List) {
        final mapped = <String>[];
        var titleSeen = false;
        for (final entry in blockOrder) {
          final id = '$entry';
          String? block;
          if (id == 'top-bar') {
            block = 'topBar';
          } else if (id == 'progress') {
            block = 'seekBar';
          } else if (id == 'main') {
            block = 'mainControls';
          } else if (id == 'volume') {
            block = 'volumeBar';
          } else if (id == 'bottom-bar') {
            block = 'bottomBar';
          } else if (id.startsWith('control-text.')) {
            if (id == qualitySlotId) {
              block = 'qualityCapsule';
            } else if (!titleSeen) {
              block = 'titleBlock';
              titleSeen = true;
            }
          }
          if (block != null && !mapped.contains(block)) mapped.add(block);
        }
        if (mapped.isNotEmpty) changes['nowPlayingBlockOrder'] = mapped;
      }
      final main = controls is Map ? controls['main'] : null;
      if (main != null && jsonEncode(main).contains('filled-outline'))
        changes['mainControlButtonStyle'] = 'roundedOutline';
    }
    num? coverPercent;
    if (portrait is Map) {
      final cover = unpack(portrait['cover']);
      final presentation = cover is Map ? unpack(cover['presentation']) : null;
      if (presentation is Map) {
        final shape = unpack(presentation['shape']);
        final playing = shape is Map ? unpack(shape['playing']) : null;
        final corners =
            playing is Map ? unpack(playing['customCorners']) : null;
        if (corners is Map)
          coverPercent = num.tryParse('${corners['topStartPercent']}');
      }
      final rotation = presentation is Map
          ? presentation['rotation'] ??
              (cover is Map ? cover['rotation'] : null)
          : null;
      if (rotation == 'disabled') changes['nowPlayingCoverRotate'] = false;
      if (rotation == 'enabled') changes['nowPlayingCoverRotate'] = true;
    }
    if (legacyPortrait is Map) {
      coverPercent ??=
          num.tryParse('${legacyPortrait['coverArtRoundedCornerPercent']}');
      final rotation = legacyPortrait['coverArtRotation'];
      if (rotation is num) changes['nowPlayingCoverRotate'] = rotation > 0;
    }
    if (coverPercent != null) {
      final radius = coverPercent.clamp(0, 50);
      changes['nowPlayingCoverRadius'] = radius;
      changes['nowPlayingDiscStyle'] = radius == 50 ? 'disc' : 'square';
    }
    if (legacyPortrait is Map) {
      final text1 = unpack(legacyPortrait['controlText1']);
      if (text1 is Map) {
        final custom = '${text1['customText'] ?? ''}';
        if (text1['protection'] == 1 || custom.contains('%format.codec%'))
          qualityTemplate = custom;
      }
    }
    if (qualityTemplate.isNotEmpty) {
      changes['qualityCapsulePill'] = true;
      changes['nowPlayingHiddenBlocks'] = [
        for (final id in profile.nowPlayingHiddenBlocks)
          if (id != 'qualityCapsule') id
      ];
      changes['qualityBadgeTemplate'] = qualityTemplate
          .replaceAll(RegExp(r'\\[nto]'), ' ')
          .replaceAll('\n', ' ')
          .trim();
    }
    List<String> rows(String key) {
      final raw = find(i, key);
      return [
        for (final row in raw is List ? raw : '$raw'.split(RegExp('[;,]')))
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
