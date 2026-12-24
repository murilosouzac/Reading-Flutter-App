import 'dart:async';
import 'dart:io';

import 'package:epub_view/epub_view.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';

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
}

/// Leitor de EPUB usando o epub_view.
///
/// - Reabre na posição salva ([Book.epubCfi]) passando `epubCfi` ao
///   [EpubController].
/// - Salva a posição atual com `generateEpubCfi()` ao trocar de capítulo,
///   periodicamente e ao sair da tela.
/// - Fonte e tema são aplicados via
///   `EpubViewBuilders<DefaultBuilderOptions>` (`textStyle`) e nas cores
///   ao redor do leitor.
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

  late Book _book;
  late final EpubController _controller;
  Timer? _saveTimer;

  double _fontSize = 18;
  ReaderTheme _theme = ReaderTheme.claro;
  String? _lastSavedCfi;
  Object? _loadError;
  bool _fileExists = true;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _lastSavedCfi = _book.epubCfi;
    _fileExists = File(_book.filePath).existsSync();

    // EpubDocument.openData recebe Uint8List; lemos os bytes do arquivo
    // local de forma síncrona. (A documentação do epub_view também cita
    // openFile, mas openData é a assinatura confirmada pelo analyze.)
    _controller = EpubController(
      document: EpubDocument.openData(File(_book.filePath).readAsBytesSync()),
      epubCfi: _book.epubCfi,
    );

    unawaited(_loadSettings());
    _saveTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _savePosition(),
    );
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _savePosition();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _fontSize = prefs.getDouble(_fontSizeKey) ?? 18;
      final themeName = prefs.getString(_themeKey);
      _theme = ReaderTheme.values.firstWhere(
        (theme) => theme.name == themeName,
        orElse: () => ReaderTheme.claro,
      );
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_fontSizeKey, _fontSize);
    await prefs.setString(_themeKey, _theme.name);
  }

  String? _currentCfi() {
    try {
      final String? cfi = _controller.generateEpubCfi();
      if (cfi == null || cfi.isEmpty) return null;
      return cfi;
    } catch (_) {
      // Documento ainda carregando ou posição indisponível.
      return null;
    }
  }

  void _savePosition() {
    final cfi = _currentCfi();
    if (cfi == null || cfi == _lastSavedCfi) return;
    _lastSavedCfi = cfi;
    _book = _book.copyWith(epubCfi: cfi, lastOpenedAt: DateTime.now());
    unawaited(widget.onBookUpdated(_book));
  }

  void _applyAppearance({double? fontSize, ReaderTheme? theme}) {
    // Guarda a posição antes de reconstruir o EpubView com a nova
    // aparência e tenta voltar para ela em seguida.
    final cfi = _currentCfi();
    setState(() {
      if (fontSize != null) _fontSize = fontSize.clamp(14, 28);
      if (theme != null) _theme = theme;
    });
    unawaited(_saveSettings());
    if (cfi != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _controller.gotoEpubCfi(cfi);
        } catch (_) {
          // Se a navegação falhar, o leitor mantém a posição atual.
        }
      });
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
                        Text('${_fontSize.round()}'),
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

  @override
  Widget build(BuildContext context) {
    final background = _theme.background;
    final foreground = _theme.foreground;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        foregroundColor: foreground,
        elevation: 0,
        title: Text(
          _book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Sumário',
            icon: const Icon(Icons.list),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          IconButton(
            tooltip: 'Aparência',
            icon: const Icon(Icons.text_fields),
            onPressed: _showAppearanceSheet,
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: EpubViewTableOfContents(controller: _controller),
        ),
      ),
      body: _buildBody(background, foreground),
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
            'que este leitor não suporta.',
        foreground: foreground,
      );
    }

    return Container(
      color: background,
      child: EpubView(
        controller: _controller,
        builders: EpubViewBuilders<DefaultBuilderOptions>(
          options: DefaultBuilderOptions(
            chapterPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
            paragraphPadding: const EdgeInsets.symmetric(horizontal: 4),
            textStyle: TextStyle(
              fontSize: _fontSize,
              height: 1.55,
              color: foreground,
            ),
          ),
        ),
        onChapterChanged: (_) => _savePosition(),
        onDocumentLoaded: (_) {
          if (_loadError != null && mounted) {
            setState(() => _loadError = null);
          }
        },
        onDocumentError: (error) {
          if (mounted) {
            setState(
              () => _loadError = error ?? Exception('Erro ao abrir o EPUB'),
            );
          }
        },
        onExternalLinkPressed: (_) {
          // Links externos não são abertos neste MVP.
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
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: foreground),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(color: foreground),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
