import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_epub_viewer/flutter_epub_viewer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../widgets/reader_chrome.dart';

/// Temas de leitura do EPUB.
enum ReaderTheme {
  claro,
  escuro,
  sepia;

  String get label => switch (this) {
    ReaderTheme.claro => 'Claro',
    ReaderTheme.escuro => 'Escuro',
    ReaderTheme.sepia => 'Sépia',
  };

  Color get background => switch (this) {
    ReaderTheme.claro => const Color(0xFFFFFFFF),
    ReaderTheme.escuro => const Color(0xFF121212),
    ReaderTheme.sepia => const Color(0xFFF4ECD8),
  };

  Color get foreground => switch (this) {
    ReaderTheme.claro => const Color(0xFF1A1A1A),
    ReaderTheme.escuro => const Color(0xFFE8E2D5),
    ReaderTheme.sepia => const Color(0xFF433422),
  };

  /// Tema correspondente no flutter_epub_viewer.
  EpubTheme get epubTheme => switch (this) {
    ReaderTheme.claro => EpubTheme.light(),
    ReaderTheme.escuro => EpubTheme.dark(),
    ReaderTheme.sepia => EpubTheme.custom(
      backgroundDecoration: BoxDecoration(color: background),
      foregroundColor: foreground,
    ),
  };
}

/// Leitor de EPUB usando o flutter_epub_viewer (epub.js em WebView).
///
/// - Reabre na posição salva ([Book.epubCfi]) via `initialCfi`.
/// - Salva a posição atual (`startCfi` do `onRelocated`) com debounce,
///   para não gravar a cada virada de página.
/// - Fonte e tema começam pelos valores salvos (`displaySettings`) e
///   podem ser trocados durante a leitura pelo controller.
/// - Sumário no drawer, a partir do `onChaptersLoaded`.
class EpubReaderScreen extends StatefulWidget {
  const EpubReaderScreen({
    super.key,
    required this.book,
    required this.onBookUpdated,
  });

  final Book book;

  /// Chamado quando o progresso muda, para a biblioteca persistir.
  final Future<void> Function(Book book) onBookUpdated;

  @override
  State<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

class _EpubReaderScreenState extends State<EpubReaderScreen> {
  static const String _fontSizeKey = 'epub_font_size';
  static const String _themeKey = 'epub_reader_theme';

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final EpubController _controller = EpubController();

  late Book _book;
  Timer? _saveDebounce;
  String? _pendingCfi;
  String? _lastSavedCfi;

  final ValueNotifier<bool> _bars = ValueNotifier<bool>(true);
  final ValueNotifier<double?> _progress = ValueNotifier<double?>(null);
  late final AppLifecycleListener _lifecycle;
  String? _locations;
  Offset? _touchStart;
  DateTime? _touchTime;
  double _fontSize = 18;
  ReaderTheme _theme = ReaderTheme.claro;
  bool _settingsLoaded = false;
  bool _epubLoaded = false;
  bool _fileExists = true;
  List<EpubChapter> _chapters = const [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _lastSavedCfi = _book.epubCfi;
    _progress.value = _book.epubProgress;
    // Salva também quando o app vai para segundo plano.
    _lifecycle = AppLifecycleListener(onPause: _flushSave);
    _fileExists = File(_book.filePath).existsSync();
    unawaited(_loadSettings());
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    // Adiado: atualizar a biblioteca durante o dispose gera erro.
    scheduleMicrotask(_flushSave);
    _lifecycle.dispose();
    _bars.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _fontSize = (prefs.getDouble(_fontSizeKey) ?? 18).clamp(14, 28);
      final themeName = prefs.getString(_themeKey);
      _theme = ReaderTheme.values.firstWhere(
        (theme) => theme.name == themeName,
        orElse: () => ReaderTheme.claro,
      );
    } catch (_) {
      // Sem preferências salvas, usa os padrões (fonte 18, tema claro).
    }
    try {
      final cache = File('${_book.filePath}.locations');
      if (await cache.exists()) _locations = await cache.readAsString();
    } catch (_) {
      // Sem cache: o viewer calcula de novo.
    }
    if (!mounted) return;
    // O viewer só monta depois disso, para o displaySettings inicial já
    // sair com a fonte e o tema salvos.
    setState(() => _settingsLoaded = true);
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_fontSizeKey, _fontSize);
    await prefs.setString(_themeKey, _theme.name);
  }

  void _onRelocated(EpubLocation location) {
    final cfi = location.startCfi;
    // progress fica 0 até as posições do livro serem calculadas.
    if (location.progress > 0) {
      _progress.value = location.progress;
      _lastProgress = location.progress;
    }
    if (cfi.isEmpty || cfi == _lastSavedCfi) return;
    _pendingCfi = cfi;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(seconds: 1), _flushSave);
  }

  double? _lastProgress;

  Future<void> _saveLocations(String locations) async {
    try {
      await File('${_book.filePath}.locations').writeAsString(locations);
    } catch (_) {
      // Cache opcional.
    }
  }

  /// Toque curto e parado no centro mostra/esconde as barras.
  void _onTouchUp(double x, double y) {
    final start = _touchStart;
    final time = _touchTime;
    _touchStart = null;
    if (start == null || time == null) return;
    if ((Offset(x, y) - start).distance < 0.02 &&
        DateTime.now().difference(time).inMilliseconds < 300 &&
        x > 0.2 &&
        x < 0.8) {
      _bars.value = !_bars.value;
    }
  }

  void _turn({required bool forward}) {
    if (!_epubLoaded) return;
    if (forward) {
      _controller.next();
    } else {
      _controller.prev();
    }
  }

  void _flushSave() {
    final cfi = _pendingCfi;
    if (cfi == null || cfi == _lastSavedCfi) return;
    _pendingCfi = null;
    _lastSavedCfi = cfi;
    _book = _book.copyWith(
      epubCfi: cfi,
      epubProgress: _lastProgress,
      lastOpenedAt: DateTime.now(),
    );
    unawaited(widget.onBookUpdated(_book));
  }

  /// Aplica fonte/tema atuais no viewer já carregado.
  ///
  /// Não deve ser chamado antes do `onEpubLoaded`: os métodos do
  /// controller exigem o livro aberto.
  Future<void> _applyAppearanceToViewer() async {
    try {
      await _controller.setFontSize(fontSize: _fontSize);
      await _controller.updateTheme(theme: _theme.epubTheme);
    } catch (_) {
      // Se o viewer ainda não estiver pronto, os valores já foram
      // salvos e valem na próxima abertura.
    }
  }

  void _applyAppearance({double? fontSize, ReaderTheme? theme}) {
    setState(() {
      if (fontSize != null) _fontSize = fontSize.clamp(14, 28);
      if (theme != null) _theme = theme;
    });
    unawaited(_saveSettings());
    if (_epubLoaded) {
      unawaited(_applyAppearanceToViewer());
    }
  }

  void _showAppearanceSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aparência da leitura',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: ReaderTheme.values.map((theme) {
                        return ChoiceChip(
                          label: Text(theme.label),
                          selected: _theme == theme,
                          onSelected: (_) {
                            _applyAppearance(theme: theme);
                            setSheetState(() {});
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Text('Tamanho da fonte'),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Diminuir fonte',
                          icon: const Icon(Icons.text_decrease),
                          onPressed: _fontSize <= 14
                              ? null
                              : () {
                                  _applyAppearance(fontSize: _fontSize - 1);
                                  setSheetState(() {});
                                },
                        ),
                        Text(_fontSize.round().toString()),
                        IconButton(
                          tooltip: 'Aumentar fonte',
                          icon: const Icon(Icons.text_increase),
                          onPressed: _fontSize >= 28
                              ? null
                              : () {
                                  _applyAppearance(fontSize: _fontSize + 1);
                                  setSheetState(() {});
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Achata a árvore de capítulos mantendo o nível de indentação.
  List<(EpubChapter, int)> _flattenChapters(
    List<EpubChapter> chapters, [
    int depth = 0,
  ]) {
    final flat = <(EpubChapter, int)>[];
    for (final chapter in chapters) {
      flat.add((chapter, depth));
      flat.addAll(_flattenChapters(chapter.subitems, depth + 1));
    }
    return flat;
  }

  Widget _buildDrawer() {
    final flat = _flattenChapters(_chapters);
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Text(
                'Sumário',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: flat.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'O sumário ainda não foi carregado ou este '
                        'livro não tem sumário.',
                      ),
                    )
                  : ListView.builder(
                      itemCount: flat.length,
                      itemBuilder: (context, index) {
                        final (chapter, depth) = flat[index];
                        return ListTile(
                          contentPadding: EdgeInsets.only(
                            left: 20 + depth * 16.0,
                            right: 16,
                          ),
                          title: Text(
                            chapter.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            _scaffoldKey.currentState?.closeDrawer();
                            try {
                              _controller.display(cfi: chapter.href);
                            } catch (_) {
                              // Livro ainda carregando; ignora o toque.
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = _theme.background;
    final foreground = _theme.foreground;

    final bottomBar = Material(
      color: background,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: IconTheme(
          data: IconThemeData(color: foreground),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'Página anterior',
                color: foreground,
                iconSize: 32,
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _turn(forward: false),
              ),
              IconButton(
                tooltip: 'Sumário',
                color: foreground,
                icon: const Icon(Icons.list),
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              IconButton(
                tooltip: 'Aparência',
                color: foreground,
                icon: const Icon(Icons.text_fields),
                onPressed: _showAppearanceSheet,
              ),
              IconButton(
                tooltip: 'Próxima página',
                color: foreground,
                iconSize: 32,
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _turn(forward: true),
              ),
            ],
          ),
        ),
      ),
    );

    // Mantém os ícones da barra de status legíveis com as barras escondidas.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _theme == ReaderTheme.escuro
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: background,
        drawer: _buildDrawer(),
        // O gesto de borda do drawer disputava com o deslizar de página.
        drawerEnableOpenDragGesture: false,
        body: ReaderChrome(
          visible: _bars,
          top: AppBar(
            backgroundColor: background,
            foregroundColor: foreground,
            title: Text(
              _book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          bottom: bottomBar,
          child: SafeArea(
            child: Column(
              children: [
                Expanded(child: _buildBody(background, foreground)),
                SizedBox(
                  height: 20,
                  child: ValueListenableBuilder<double?>(
                    valueListenable: _progress,
                    builder: (_, value, __) => Text(
                      value == null ? '' : '${(value * 100).round()}%',
                      style: TextStyle(color: foreground, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(Color background, Color foreground) {
    if (!_fileExists) {
      return _EpubMessage(
        icon: Icons.error_outline,
        title: 'Arquivo não encontrado',
        message:
            'A cópia local de "${_book.title}" não existe mais. '
            'Exclua o livro da biblioteca e importe novamente.',
        foreground: foreground,
      );
    }

    if (_loadError != null) {
      return _EpubMessage(
        icon: Icons.menu_book_outlined,
        title: 'Não foi possível abrir este EPUB',
        message:
            'O arquivo pode estar corrompido ou protegido por DRM, '
            'que este leitor não suporta.\n\n$_loadError',
        foreground: foreground,
      );
    }

    if (!_settingsLoaded) {
      return Center(child: CircularProgressIndicator(color: foreground));
    }

    final savedCfi = _book.epubCfi;
    return ColoredBox(
      color: background,
      child: EpubViewer(
        epubController: _controller,
        epubSource: EpubSource.fromFile(File(_book.filePath)),
        initialCfi: (savedCfi == null || savedCfi.isEmpty) ? null : savedCfi,
        displaySettings: EpubDisplaySettings(
          flow: EpubFlow.paginated,
          snap: true,
          spread: EpubSpread.none,
          fontSize: _fontSize.round(),
          theme: _theme.epubTheme,
        ),
        onEpubLoaded: () {
          _epubLoaded = true;
          // Garante fonte/tema atuais caso tenham sido trocados
          // enquanto o livro ainda carregava.
          unawaited(_applyAppearanceToViewer());
        },
        onChaptersLoaded: (chapters) {
          if (!mounted) return;
          setState(() => _chapters = chapters);
        },
        onRelocated: _onRelocated,
        // Evita recalcular as posições (lê todos os capítulos) a cada abertura.
        initialLocations: _locations,
        onLocationsGenerated: (value) {
          _locations = value;
          unawaited(_saveLocations(value));
        },
        onTouchDown: (x, y) {
          _touchStart = Offset(x, y);
          _touchTime = DateTime.now();
        },
        onTouchUp: _onTouchUp,
        onLoadError: (error) {
          if (!mounted) return;
          setState(() => _loadError = error.message);
        },
      ),
    );
  }
}

class _EpubMessage extends StatelessWidget {
  const _EpubMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.foreground,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: foreground),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(color: foreground),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(color: foreground),
              textAlign: TextAlign.center,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
