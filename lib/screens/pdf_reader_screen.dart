import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models/book.dart';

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

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _currentPage = _book.lastPage ?? 1;
    _totalPages = _book.totalPages;
    _fileExists = File(_book.filePath).existsSync();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _persistProgress();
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
    if (total > 0 && total != _totalPages) {
      setState(() => _totalPages = total);
      _scheduleSave();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final total = _totalPages;
    final progress =
        (total != null && total > 0) ? (_currentPage / total).clamp(0.0, 1.0) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: !_fileExists
          ? _MissingFileMessage(title: _book.title)
          : Column(
              children: [
                Expanded(
                  child: PdfViewer.file(
                    _book.filePath,
                    initialPageNumber: _book.lastPage ?? 1,
                    params: PdfViewerParams(
                      margin: 12,
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      onPageChanged: _onPageChanged,
                      onViewerReady: _onViewerReady,
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (progress != null) ...[
                          LinearProgressIndicator(
                            value: progress,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          total != null && total > 0
                              ? 'Página $_currentPage de $total'
                              : 'Página $_currentPage',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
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
