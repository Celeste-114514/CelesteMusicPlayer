import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/pipe_client.dart';
import '../theme/symfonium_theme.dart';
import 'celeste_dialog.dart';
import 'track_context_menu.dart';

Future<void> showGeniusSearchDialog(
  BuildContext context, {
  required CelestePipeClient client,
  required SymfoniumPalette palette,
  String initialQuery = '',
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => GeniusSearchDialog(
      client: client,
      palette: palette,
      initialQuery: initialQuery,
    ),
  );
}

class GeniusSearchDialog extends StatefulWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final String initialQuery;

  const GeniusSearchDialog({
    super.key,
    required this.client,
    required this.palette,
    this.initialQuery = '',
  });

  @override
  State<GeniusSearchDialog> createState() => _GeniusSearchDialogState();
}

class _GeniusSearchDialogState extends State<GeniusSearchDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialQuery);
  bool _loading = false;
  String? _error;
  String _webUrl = '';
  List<Map<String, dynamic>> _songs = const [];
  List<Map<String, dynamic>> _artists = const [];
  List<Map<String, dynamic>> _albums = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isNotEmpty) {
      _search(widget.initialQuery.trim());
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String raw) async {
    final query = raw.trim();
    if (query.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _webUrl = Uri.https('genius.com', '/search', {'q': query}).toString();
    });
    try {
      final resp = await widget.client
          .sendCommand('genius', {'action': 'search', 'query': query});
      if (!mounted) return;
      if (resp['ok'] != true || resp['data'] is! Map) {
        setState(() {
          _loading = false;
          _error = (resp['error'] ?? 'Genius 检索失败').toString();
        });
        return;
      }
      final data = Map<String, dynamic>.from(resp['data'] as Map);
      List<Map<String, dynamic>> parseList(dynamic v) => (v as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        _loading = false;
        _webUrl = (data['webUrl'] ?? _webUrl).toString();
        _songs = parseList(data['songs']);
        _artists = parseList(data['artists']);
        _albums = parseList(data['albums']);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openUrl(String url) async {
    if (url.isEmpty) return;
    final res =
        await widget.client.sendCommand('genius', {'action': 'open', 'url': url});
    if (res['ok'] != true) {
      await openMusicSearch(_ctrl.text.trim(), genius: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final hasAny =
        _songs.isNotEmpty || _artists.isNotEmpty || _albums.isNotEmpty;
    return CelesteDialog(
      title: 'Genius 音乐搜索',
      subtitle: '在线检索歌曲、歌词解析、专辑与艺术家条目',
      icon: Icons.travel_explore_rounded,
      maxWidth: 640,
      content: SizedBox(
        width: 580,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    autofocus: widget.initialQuery.trim().isEmpty,
                    onSubmitted: _search,
                    decoration: InputDecoration(
                      hintText: '输入歌名、歌手或专辑名…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: p.surfaceHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : () => _search(_ctrl.text),
                  child: const Text('搜索'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: 18, color: Theme.of(context).colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: 13),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          openMusicSearch(_ctrl.text.trim(), genius: true),
                      child: const Text('浏览器打开'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: !hasAny && !_loading
                  ? Center(
                      child: Text(
                        _ctrl.text.trim().isEmpty
                            ? '输入关键词后点击搜索，获取 Genius 词条与歌词页'
                            : '暂无匹配结果，可尝试更换关键词或在浏览器中打开',
                        style: TextStyle(color: p.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        if (_songs.isNotEmpty) ...[
                          _sectionTitle('歌曲 (${_songs.length})', p),
                          for (final s in _songs)
                            _resultTile(
                              title: (s['title'] ?? '').toString(),
                              subtitle: [
                                (s['artist'] ?? '').toString(),
                                if ((s['releaseDate'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  s['releaseDate'].toString(),
                              ].where((e) => e.isNotEmpty).join(' · '),
                              thumb: (s['thumbnail'] ?? '').toString(),
                              url: (s['url'] ?? '').toString(),
                              icon: Icons.music_note_rounded,
                              p: p,
                            ),
                        ],
                        if (_albums.isNotEmpty) ...[
                          _sectionTitle('专辑 (${_albums.length})', p),
                          for (final a in _albums)
                            _resultTile(
                              title: (a['name'] ?? '').toString(),
                              subtitle: [
                                (a['artist'] ?? '').toString(),
                                if ((a['releaseDate'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  a['releaseDate'].toString(),
                              ].where((e) => e.isNotEmpty).join(' · '),
                              thumb: (a['thumbnail'] ?? '').toString(),
                              url: (a['url'] ?? '').toString(),
                              icon: Icons.album_outlined,
                              p: p,
                            ),
                        ],
                        if (_artists.isNotEmpty) ...[
                          _sectionTitle('艺术家 (${_artists.length})', p),
                          for (final ar in _artists)
                            _resultTile(
                              title: (ar['name'] ?? '').toString(),
                              subtitle: 'Genius 艺术家主页',
                              thumb: (ar['thumbnail'] ?? '').toString(),
                              url: (ar['url'] ?? '').toString(),
                              icon: Icons.person_outline_rounded,
                              p: p,
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (_webUrl.isNotEmpty)
          TextButton.icon(
            onPressed: () => _openUrl(_webUrl),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('在 Genius 网页查看'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text, SymfoniumPalette p) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
        child: Text(
          text,
          style: TextStyle(
              color: p.accent, fontWeight: FontWeight.w700, fontSize: 12),
        ),
      );

  Widget _resultTile({
    required String title,
    required String subtitle,
    required String thumb,
    required String url,
    required IconData icon,
    required SymfoniumPalette p,
  }) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 42,
          height: 42,
          color: p.surfaceHigh,
          child: thumb.isNotEmpty
              ? Image.network(
                  thumb,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      Icon(icon, size: 20, color: p.muted),
                )
              : Icon(icon, size: 20, color: p.muted),
        ),
      ),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: p.onBg, fontWeight: FontWeight.w600)),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '复制链接',
            icon: Icon(Icons.copy_rounded, size: 16, color: p.muted),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制 Genius 链接')),
              );
            },
          ),
          IconButton(
            tooltip: '打开词条',
            icon: Icon(Icons.open_in_new_rounded, size: 18, color: p.accent),
            onPressed: () => _openUrl(url),
          ),
        ],
      ),
      onTap: () => _openUrl(url),
    );
  }
}
