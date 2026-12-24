import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../widgets/reader_chrome.dart';

/// Leitor de PDF usando o pdfrx.
///
/// Reabre na última página salva ([Book.lastPage]) via
/// `initialPageNumber` e salva a página atual pelo callback
/// `PdfViewerParams.onPageChanged`.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({
    super.key,
    required this.book,
    required this.onBookUpdated,
  });

  final Book book;

  /// Chamado quando o progresso muda, para a biblioteca persistir.
  final Future<void> Function(Book book) onBookUpdated;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late Book _book;
  late int _currentPage;
  int? _totalPages;
  Timer? _saveTimer;
  bool _fileExists = true;
  bool _loadFailed = false;

  /// Margem ao redor das páginas (mesma passada ao PdfViewerParams).
  static const double _margin = 12;

  /// Zoom relativo à largura da página (1.0 = ajustado à largura).
  static const String _zoomKey = 'pdf_zoom_factor';
  final PdfViewerController _controller = PdfViewerController();
  final ValueNotifier<bool> _bars = ValueNotifier<bool>(true);
  final ValueNotifier<double> _zoom = ValueNotifier<double>(1);
  Timer? _zoomTimer;
  late final AppLifecycleListener _lifecycle;

  Future<void> _askPage() async {
    final total = _totalPages;
    if (total == null || !_controller.isReady) return;
    var typed = '';
    final page = await showDialog<int>(
      context: context,
      builder: (dialog) {
        void confirm() => Navigator.of(dialog).pop(int.tryParse(typed.trim()));
        return AlertDialog(
          title: const Text('Ir para a página'),
          content: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(hintText: '1 a $total'),
            onChanged: (value) => typed = value,
            onSubmitted: (_) => confirm(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(onPressed: confirm, child: const Text('Ir')),
          ],
        );
      },
    );
    if (page == null || !mounted || !_controller.isReady) return;
    await _controller.goToPage(pageNumber: page.clamp(1, total));
  }

  double get _fitWidthZoom {
    final page = _controller.layout.pageLayouts[_currentPage - 1];
    return (_controller.viewSize.width - _margin * 2) / page.width;
  }

  void _onZoomChanged() {
    if (!_controller.isReady) return;
    final factor = _controller.currentZoom / _fitWidthZoom;
    if ((factor - _zoom.value).abs() < 0.01) return;
    _zoom.value = factor;
    _zoomTimer?.cancel();
    _zoomTimer = Timer(const Duration(milliseconds: 600), () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_zoomKey, factor);
    });
  }

  void _setZoom(double factor) {
    if (!_controller.isReady) return;
    unawaited(
      _controller.setZoom(
        _controller.centerPosition,
        _fitWidthZoom * factor.clamp(0.5, 4.0),
      ),
    );
  }

  void _fit({required bool width}) {
    if (!_controller.isReady) return;
    unawaited(
      _controller.goTo(
        width
            ? _controller.calcMatrixFitWidthForPage(pageNumber: _currentPage)
            : _controller.calcMatrixForFit(pageNumber: _currentPage),
      ),
    );
  }

  Future<void> _restoreZoom() async {
    final prefs = await SharedPreferences.getInstance();
    final factor = prefs.getDouble(_zoomKey);
    if (!mounted || !_controller.isReady) return;
    if (factor != null) {
      final zoom = _fitWidthZoom * factor.clamp(0.5, 4.0);
      final page = _controller.layout.pageLayouts[_currentPage - 1];
      // Ancora no topo da página salva, para não trocar de página.
      await _controller.goTo(
        _controller.calcMatrixFor(
          Offset(
            page.center.dx,
            page.top + _controller.viewSize.height / (2 * zoom),
          ),
          zoom: zoom,
        ),
        duration: Duration.zero,
      );
    }
    if (!mounted) return;
    _controller.addListener(_onZoomChanged);
    _onZoomChanged();
  }

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _currentPage = _book.lastPage ?? 1;
    _totalPages = _book.totalPages;
    _fileExists = File(_book.filePath).existsSync();
    _lifecycle = AppLifecycleListener(onPause: _persistProgress);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    scheduleMicrotask(_persistProgress);
    _zoomTimer?.cancel();
    _controller.removeListener(_onZoomChanged);
    _lifecycle.dispose();
    _bars.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _persistProgress() {
    final updated = _book.copyWith(
      lastPage: _currentPage,
      totalPages: _totalPages,
      lastOpenedAt: DateTime.now(),
    );
    if (updated.lastPage == _book.lastPage &&
        updated.totalPages == _book.totalPages &&
        _book.lastOpenedAt != null) {
      return;
    }
    _book = updated;
    unawaited(widget.onBookUpdated(updated));
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _persistProgress);
  }

  void _onPageChanged(int? pageNumber) {
    if (pageNumber == null || pageNumber == _currentPage) return;
    setState(() => _currentPage = pageNumber);
    _scheduleSave();
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    final total = document.pages.length;
    // Página salva além do fim do arquivo não pode estourar o índice.
    if (total > 0 && _currentPage > total) _currentPage = total;
    if (total > 0 && total != _totalPages) {
      setState(() => _totalPages = total);
      _scheduleSave();
    }
    unawaited(_restoreZoom());
  }

  Widget _button(String tooltip, IconData icon, VoidCallback onPressed) =>
      IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = Text(
      _book.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (!_fileExists) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: _MissingFileMessage(title: _book.title),
      );
    }
    final total = _totalPages;

    final bottom = Material(
      color: colors.surface,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _zoom,
              builder: (_, zoom, __) => Row(
                children: [
                  _button(
                    'Diminuir zoom',
                    Icons.zoom_out,
                    () => _setZoom(zoom - 0.25),
                  ),
                  Expanded(
                    child: Slider(
                      min: 0.5,
                      max: 4,
                      value: zoom.clamp(0.5, 4.0),
                      label: '${(zoom * 100).round()}%',
                      divisions: 14,
                      onChanged: _setZoom,
                    ),
                  ),
                  _button(
                    'Aumentar zoom',
                    Icons.zoom_in,
                    () => _setZoom(zoom + 0.25),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _button(
                  'Ajustar à largura',
                  Icons.fit_screen_outlined,
                  () => _fit(width: true),
                ),
                TextButton(
                  onPressed: _askPage,
                  child: Text(
                    total != null && total > 0
                        ? 'Página $_currentPage de $total'
                        : 'Página $_currentPage',
                  ),
                ),
                _button(
                  'Página inteira',
                  Icons.crop_portrait,
                  () => _fit(width: false),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      backgroundColor: colors.surfaceContainerHighest,
      body: ReaderChrome(
        visible: _bars,
        top: AppBar(title: title),
        bottom: bottom,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: _loadFailed
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Não foi possível abrir este PDF. Ele pode estar '
                            'corrompido ou protegido por senha.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : PdfViewer.file(
                        _book.filePath,
                        controller: _controller,
                        initialPageNumber: _book.lastPage ?? 1,
                        params: PdfViewerParams(
                          margin: _margin,
                          backgroundColor: colors.surfaceContainerHighest,
                          onPageChanged: _onPageChanged,
                          onViewerReady: _onViewerReady,
                          onDocumentLoadFinished: (_, succeeded) {
                            if (!succeeded && mounted) {
                              setState(() => _loadFailed = true);
                            }
                          },
                          onGeneralTap: _onTap,
                        ),
                      ),
              ),
              if (total != null && total > 0)
                LinearProgressIndicator(
                  value: (_currentPage / total).clamp(0.0, 1.0),
                  minHeight: 3,
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _onTap(
    BuildContext _,
    PdfViewerController __,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    if (details.type != PdfViewerGeneralTapType.tap) return false;
    _bars.value = !_bars.value;
    return true;
  }
}

class _MissingFileMessage extends StatelessWidget {
  const _MissingFileMessage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 56),
            const SizedBox(height: 16),
            Text(
              'Arquivo não encontrado',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'A cópia local de "$title" não existe mais. '
              'Exclua o livro da biblioteca e importe novamente.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
