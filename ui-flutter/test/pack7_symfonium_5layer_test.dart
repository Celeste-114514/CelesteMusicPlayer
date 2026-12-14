import 'dart:convert';
import 'dart:io';

import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/symfonium_template.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

class _Pack7NowPlayingClient extends Pack2Client {
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    if (command == 'nowPlaying') {
      return {
        'ok': true,
        'data': {
          'lyricState': 'ready',
          'lines': [
            {'t': 0.0, 'text': '第一行实时歌词'},
            {'t': 12.0, 'text': '第二行实时歌词'}
          ],
          'audio': {
            'codec': 'flac',
            'bitDepth': 24,
            'sampleRate': 96000,
            'kbps': 2850,
            'channels': 2
          }
        }
      };
    }
    return super.sendCommand(command, extra);
  }
}

void main() {
  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(1400, 1000), bool settle = true}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  group('5F 动态字符串与条件公式引擎', () {
    test('支持基础变量、采样率 kHz 自动转换、可选块空值隐藏与 Symphi Hi-Res 公式', () {
      const hires = {
        'title': '星光',
        'artist': '黑木渚',
        'album': '黑キ渚',
        'codec': 'flac',
        'bitdepth': 24,
        'samplerate': 96000,
        'bitrate': 2850,
        'channels': 2,
      };
      expect(
        SymfoniumStringFormatter.format(
            '%title% · %format.codec% (%format.bitdepth%-bit/%format.samplerate%kHz)',
            hires),
        '星光 · flac (24-bit/96kHz)',
      );

      // 可选块：year 为空或 0 时整体隐藏
      expect(
        SymfoniumStringFormatter.format(
            '%album%{ • %year%}', {...hires, 'year': ''}),
        '黑キ渚',
      );
      expect(
        SymfoniumStringFormatter.format(
            '%album%{ • %year%}', {...hires, 'year': 2024}),
        '黑キ渚 • 2024',
      );

      // Symphi 真实风格多条件 + 区间运算 []
      const formula =
          '{%|format.codec+="flac" && format.samplerate>"50" && format.bitdepth>"23"% Ultra Hi-Res: %format.codec% (%format.bitdepth%-bit/%format.samplerate%kHz)}'
          '{%|format.codec+="flac" && format.samplerate[]"40".."50" && format.bitdepth=="16"% CD Lossless}';
      expect(
        SymfoniumStringFormatter.format(formula, hires),
        'Ultra Hi-Res: flac (24-bit/96kHz)',
      );
      expect(
        SymfoniumStringFormatter.format(formula, {
          'codec': 'flac',
          'bitdepth': 16,
          'samplerate': 44100,
        }),
        'CD Lossless',
      );

      // 语法残缺括号不崩溃安全兜底
      expect(
        () => SymfoniumStringFormatter.format(
            '{%|format.codec=="flac"% unclosed %title%', hires),
        returnsNormally,
      );
    });
  });

  group('五层模型默认值零漂移与分层视图', () {
    test('默认 UiProfile 保持出厂可见积木且五层视图与 JSON 往返无损', () {
      final p = UiProfile();
      expect(
          p.nowPlayingVisibleBlocks, ['titleBlock', 'seekBar', 'mainControls', 'bottomBar']);
      expect(p.themeLayer.fontFamilyChoice, 'system');
      expect(p.materialLayer.nowPlayingBgStyle, 'aurora');
      expect(p.materialLayer.nowPlayingProtection, 'none');
      expect(p.shellLayer.nowPlayingPaneLayout, 'twoPaneSwitch');
      expect(p.shellLayer.miniBarMarginH, 10);
      expect(p.layoutLayer.visibleBlocks, p.nowPlayingVisibleBlocks);
      expect(p.slotLayer.mainControlButtonStyle, 'circleAccent');
      expect(p.slotLayer.qualityCapsulePill, isFalse);

      // 核心积木 mainControls 与 titleBlock 不允许被隐藏
      final guarded = p.copyWith({
        'nowPlayingHiddenBlocks': ['mainControls', 'titleBlock', 'topBar']
      });
      expect(guarded.nowPlayingHiddenBlocks, ['topBar']);

      // 显式 nowPlayingCoverRadius 不应被 nowPlayingDiscStyle: 'square' 覆盖成 5
      final customSquare = p.copyWith({
        'nowPlayingDiscStyle': 'square',
        'nowPlayingCoverRadius': 2,
      });
      expect(customSquare.nowPlayingCoverRadius, 2);

      // JSON 编码/解码往返无损
      final roundTrip = UiProfile.decode(customSquare.encode());
      expect(roundTrip.toJson(), customSquare.toJson());
    });
  });

  group('Symfonium 双 Schema 深度导入（离线夹具 + 7 份真 JSON）', () {
    late Directory temp;
    late UiProfileController controller;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('celeste-pack7-');
      controller =
          UiProfileController(file: File('${temp.path}/profile.json'));
    });

    tearDown(() async {
      controller.dispose();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    test('离线 v16 GLASS/积木重排/圆角 夹具与 v15 分号 home.rows/胶囊公式夹具精准映射', () {
      // v16 夹具（综合 Qobuz GLASS + Samsung 64dp/bottom-bar前置 + 3%封面角）
      final v16Json = jsonEncode({
        'name': 'Fixture v16',
        'appVersion': '16.0.0',
        'style': jsonEncode({
          'a': {
            'dark.mode': 'auto_black',
            'theme.color.seed': '-16777216',
            'theme.color.palette': 'Monochrome',
            'theme.color.contrast': 'very.high',
            'typography': 'Custom',
            'typography.custom': 'Outfit',
            'theme.corner.size.custom': 8,
          },
          'd': {
            'top.bar.background.effect': jsonEncode({'kind': 'GLASS'}),
          },
          'i': {
            'home.rows': 's:icon;q:randomalbums;q:recentalbums',
            'home.rows.hidden': 'q:favoriteartists',
            'now.playing.page.configuration': jsonEncode({
              'schemaVersion': 1,
              'compact': {
                'layout': {
                  'floating': true,
                  'cornerRadiusDp': 64,
                  'margins': {'horizontalDp': 25}
                },
                'progress': {'style': 'bottom'}
              },
              'portrait': {
                'background': {
                  'style': 'glow',
                  'protection': 'vertical-bottom',
                  'protectionTransparencyPercent': 60,
                },
                'cover': {
                  'presentation': {
                    'shape': {
                      'playing': {
                        'source': 'custom',
                        'customCorners': {'topStartPercent': 3}
                      }
                    }
                  }
                },
                'controls': {
                  'layout': {
                    'order': [
                      'top-bar',
                      'control-text.1',
                      'bottom-bar',
                      'progress',
                      'main'
                    ]
                  },
                  'main': {
                    'slots': [
                      {
                        'slot': {
                          'presentation': {
                            'iconAppearance': {
                              'active': {'treatment': 'filled-outline'}
                            }
                          }
                        }
                      }
                    ]
                  }
                }
              }
            })
          }
        })
      });
      controller.importFromJson(v16Json);
      final p16 = controller.profile;
      expect(p16.themeMode, 'amoled');
      expect(p16.fontFamilyChoice, 'geometric');
      expect(p16.surfaceMaterial, 'liquidGlass');
      expect(p16.nowPlayingBgStyle, 'glow');
      expect(p16.nowPlayingProtection, 'verticalBottom');
      expect(p16.nowPlayingProtectionOpacity, 60);
      expect(p16.miniBarCornerRadius, 64);
      expect(p16.miniBarProgressStyle, 'bottomLine');
      expect(p16.nowPlayingCoverRadius, 3);
      expect(p16.mainControlButtonStyle, 'roundedOutline');
      expect(p16.nowPlayingBlockOrder.indexOf('bottomBar'),
          lessThan(p16.nowPlayingBlockOrder.indexOf('seekBar')));
      expect(p16.homeSections.first.id, 'random');

      // v15 Symphi 双胶囊夹具
      controller.reset();
      final v15Json = jsonEncode({
        'name': 'Symphi Fixture',
        'appVersion': '15.1.0',
        'style': jsonEncode({
          'a': {
            'dark.mode': 'black',
            'theme.color.now.playing.style': 'dominant',
            'theme.color.palette': 'Vibrant',
          },
          'd': {},
          'i': {
            'home.rows': 's:icon;q:rediscoveralbums;q:recentalbums',
            'now.playing.page.configuration': jsonEncode({
              'compactConfiguration': {
                'floating': true,
                'playerCornerRadius': 30,
                'playerMargins': {'horizontal': 54},
              },
              'portraitConfiguration': {
                'backgroundStyle': 12,
                'backgroundProtectionTransparency': 47,
                'coverArtRoundedCornerPercent': 2,
                'controlText1': {
                  'protection': 1,
                  'customText':
                      '{%|format.codec+="flac"% Hi-Res %format.codec%}'
                }
              }
            })
          }
        })
      });
      controller.importFromJson(v15Json);
      final p15 = controller.profile;
      expect(p15.themeMode, 'amoled');
      expect(p15.dynamicNowPlayingColor, isTrue);
      expect(p15.nowPlayingBgStyle, 'coverBlur');
      expect(p15.nowPlayingCoverRadius, 2);
      expect(p15.qualityCapsulePill, isTrue);
      expect(p15.nowPlayingVisibleBlocks, contains('qualityCapsule'));
      expect(p15.qualityBadgeTemplate, contains('%format.codec%'));
    });

    test('若本机存在 7 份真实 Symfonium JSON 文件，逐一导入均成功无异常', () {
      const realFiles = [
        r'C:\Users\MSI\Downloads\full_application_style_qobuz_1.0.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_symphi_formerly_called_double_capsule_2.1.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_spotie_0.9.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_apple_music_for_symfonium_2.5.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_stellar_material_4.1.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_samsung_music_3.3.0.json',
        r'C:\Users\MSI\Downloads\full_application_style_tidal_for_symfonium_4.2.0.json',
      ];
      for (final path in realFiles) {
        final f = File(path);
        if (!f.existsSync()) continue;
        controller.reset();
        final summary = controller.importFromJson(f.readAsStringSync());
        expect(summary, contains('Symfonium 已导入'), reason: '文件 $path 应成功导入');
      }
    });
  });

  group('NowPlayingOverlay 与自定义中心五层渲染零溢出验收', () {
    testWidgets('7 套内置预设 + PC 三舱同屏(宽/窄回退) + 单列居中全部渲染零异常',
        (tester) async {
      final c = UiProfileController.instance;
      final old = c.profile;
      addTearDown(() => c.profile = old);
      void noop() {}

      Widget buildOverlay() => NowPlayingOverlay(
            palette: SymfoniumPalette.fromProfile(c.profile, Brightness.dark),
            client: _Pack7NowPlayingClient(),
            playback: const LivePlaybackState(
              trackId: 't1',
              title: 'あたしの心臓あげる',
              artist: '黒木渚',
              album: '黒キ渚',
              positionSeconds: 45,
              durationSeconds: 240,
              isPlaying: true,
            ),
            dynamicFill: const Color(0xFF2B6F8C),
            dynamicAccent: const Color(0xFF6BA6C9),
            onClose: noop,
            onTogglePlay: noop,
            onPrevious: noop,
            onNext: noop,
            onToggleFavorite: noop,
            onOpenQueue: noop,
            onOpenAudioSettings: noop,
            onSeekSeconds: (_) {},
            onVolumeChanged: (_) {},
            onCycleOrder: (_) {},
          );

      // 1. 逐一挂载全部 7 套内置预设
      for (final preset in builtInThemePresets) {
        c.profile = preset.profile;
        await mount(tester, buildOverlay(),
            size: const Size(1360, 900), settle: false);
        expect(tester.takeException(), isNull,
            reason: '预设 ${preset.name} 渲染播放页不应发生溢出或异常');
      }

      // 2. PC 宽屏三舱同屏工作台（1400×1000）：封面 + 常驻歌词 + 控制区同时可见
      c.profile = UiProfile().copyWith({
        'nowPlayingPaneLayout': 'threePaneStudio',
        'nowPlayingBgStyle': 'glow',
        'nowPlayingProtection': 'verticalBottom',
      });
      await mount(tester, buildOverlay(),
          size: const Size(1400, 1000), settle: false);
      expect(find.byKey(const ValueKey('rotating-disc')), findsOneWidget);
      expect(find.text('第一行实时歌词'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. 窄窗自动回退双舱（820×860）零溢出
      await mount(tester, buildOverlay(),
          size: const Size(820, 860), settle: false);
      expect(tester.takeException(), isNull);

      // 4. 单列居中模式零溢出
      c.profile = UiProfile().copyWith({
        'nowPlayingPaneLayout': 'centeredStack',
        'qualityCapsulePill': true,
        'nowPlayingHiddenBlocks': <String>[],
      });
      await mount(tester, buildOverlay(),
          size: const Size(960, 900), settle: false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('自定义中心支持播放页积木拖拽重排与音质公式实时预览', (tester) async {
      final temp = Directory.systemTemp.createTempSync('celeste-pack7-ui-');
      final controller =
          UiProfileController(file: File('${temp.path}/profile.json'));
      addTearDown(() {
        controller.dispose();
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });

      await mount(tester,
          InterfaceCustomizerPage(controller: controller, embedded: true));
      await tester.tap(find.text('底栏与播放页'));
      await tester.pumpAndSettle();

      final listFinder = find.byKey(const ValueKey(2));
      for (var i = 0; i < 6 && find.byType(ReorderableListView).evaluate().isEmpty; i++) {
        await tester.drag(listFinder, const Offset(0, -400));
        await tester.pumpAndSettle();
      }

      // 拖拽播放页积木顺序
      final reorderList = find.byType(ReorderableListView);
      expect(reorderList, findsWidgets);
      final npReorder =
          tester.widgetList<ReorderableListView>(reorderList).first;
      final beforeFirst = controller.profile.nowPlayingBlockOrder.first;
      npReorder.onReorder!(0, 3);
      await tester.pumpAndSettle();
      expect(controller.profile.nowPlayingBlockOrder[2], beforeFirst);

      // 滚动到 5F 原子插槽卡片并点击音质公式快捷模板
      final symphiBtn = find.text('Symphi 双胶囊完整规格');
      for (var i = 0; i < 8 && symphiBtn.evaluate().isEmpty; i++) {
        await tester.drag(listFinder, const Offset(0, -450));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(symphiBtn);
      await tester.pumpAndSettle();
      await tester.tap(symphiBtn);
      await tester.pumpAndSettle();
      expect(controller.profile.qualityBadgeTemplate, contains('%format.codec%'));
      expect(find.textContaining('公式预览：Hi-Res Lossless'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
