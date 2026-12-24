import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../services/library_service.dart';
import 'epub_reader_screen.dart';
import 'pdf_reader_screen.dart';

/// Tela inicial: biblioteca de livros importados.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final LibraryService _service = LibraryService();
  final TextEditingController _searchController = TextEditingController();

  List<Book> _books = <Book>[];
  String _query = '';
  bool _loading = true;
  bool _importing = false;
  BookSort _sort = BookSort.recentes;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final books = await _service.loadBooks();
    final prefs = await SharedPreferences.getInstance();
    final sort = prefs.getString('library_sort');
    if (!mounted) return;
    setState(() {
      if (sort == BookSort.titulo.name) _sort = BookSort.titulo;
      _books = books;
      _loading = false;
    });
  }

  List<Book> get _visibleBooks {
    final query = _query.trim().toLowerCase();
    final books = Book.sorted(_books, _sort);
    if (query.isEmpty) return books;
    return books
        .where((book) => book.title.toLowerCase().contains(query))
        .toList();
  }

  Future<void> _setSort(BookSort sort) async {
    setState(() => _sort = sort);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('library_sort', sort.name);
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final outcome = await _service.importBooks(_books);
      if (!mounted) return;
      setState(() => _books = outcome.books);

      final messages = <String>[];
      if (outcome.added == 1) {
        messages.add('1 livro importado.');
      } else if (outcome.added > 1) {
        messages.add('${outcome.added} livros importados.');
      }
      if (outcome.duplicates == 1) {
        messages.add('1 arquivo já estava na biblioteca.');
      } else if (outcome.duplicates > 1) {
        messages.add(
          '${outcome.duplicates} arquivos já estavam na biblioteca.',
        );
      }
      messages.addAll(outcome.errors);

      if (messages.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(messages.join('\n'))));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível importar. Tente novamente.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _onBookUpdated(Book updated) async {
    final index = _books.indexWhere((book) => book.id == updated.id);
    if (index < 0) return;
    final books = List<Book>.of(_books);
    books[index] = updated;
    if (mounted) {
      setState(() => _books = books);
    } else {
      _books = books;
    }
    await _service.saveBooks(books);
  }

  Future<void> _openBook(Book book) async {
    final opened = book.copyWith(lastOpenedAt: DateTime.now());
    await _onBookUpdated(opened);
    if (!mounted) return;

    final Widget reader = switch (opened.format) {
      BookFormat.pdf => PdfReaderScreen(
        book: opened,
        onBookUpdated: _onBookUpdated,
      ),
      BookFormat.epub => EpubReaderScreen(
        book: opened,
        onBookUpdated: _onBookUpdated,
      ),
    };

    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => reader));
  }

  Future<void> _confirmDelete(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Excluir livro?'),
          content: Text(
            '"${book.title}" será removido da biblioteca e a cópia '
            'local do arquivo será apagada. O arquivo original no '
            'celular não é afetado.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Excluir'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    await _service.deleteBookFile(book);
    final books = _books.where((item) => item.id != book.id).toList();
    await _service.saveBooks(books);
    if (!mounted) return;
    setState(() => _books = books);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${book.title}" excluído da biblioteca.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleBooks = _visibleBooks;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Minha biblioteca'),
        actions: [
          PopupMenuButton<BookSort>(
            tooltip: 'Ordenar',
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: _setSort,
            itemBuilder: (_) => const [
              PopupMenuItem(value: BookSort.recentes, child: Text('Recentes')),
              PopupMenuItem(value: BookSort.titulo, child: Text('Título')),
            ],
          ),
        ],
        bottom: _importing
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importing ? null : _import,
        icon: _importing
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.add),
        label: Text(_importing ? 'Importando…' : 'Importar livros'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    _books.isEmpty
                        ? 'Seus PDF e EPUB, num lugar só.'
                        : _books.length == 1
                        ? '1 livro na biblioteca'
                        : '${_books.length} livros na biblioteca',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_books.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: SearchBar(
                      controller: _searchController,
                      hintText: 'Buscar pelo título',
                      leading: const Icon(Icons.search),
                      trailing: _query.isEmpty
                          ? null
                          : <Widget>[
                              IconButton(
                                tooltip: 'Limpar busca',
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                              ),
                            ],
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                Expanded(
                  child: _books.isEmpty
                      ? _EmptyLibrary(onImport: _import)
                      : visibleBooks.isEmpty
                      ? _NoSearchResults(query: _query)
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          itemCount: visibleBooks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final book = visibleBooks[index];
                            return _BookCard(
                              book: book,
                              onTap: () => _openBook(book),
                              onDelete: () => _confirmDelete(book),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.onTap,
    required this.onDelete,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  static const List<Color> _coverColors = <Color>[
    Color(0xFF386A5C),
    Color(0xFF7A4A2B),
    Color(0xFF44546A),
    Color(0xFF6B3A5B),
    Color(0xFF8A6D1F),
    Color(0xFF4A5D23),
  ];

  Color get _coverColor {
    final hash = book.title.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
    return _coverColors[hash % _coverColors.length];
  }

  String get _importedLabel {
    final date = book.importedAt;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return 'Importado em $day/$month/${date.year}';
  }

  String get _sizeLabel {
    final bytes = book.fileSizeBytes;
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = book.progress;
    final progressLabel = book.progressLabel;

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 76,
                decoration: BoxDecoration(
                  color: _coverColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      book.format == BookFormat.pdf
                          ? Icons.picture_as_pdf_outlined
                          : Icons.menu_book_outlined,
                      color: Colors.white,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.format.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      <String>[
                        book.format.label,
                        _importedLabel,
                        if (_sizeLabel.isNotEmpty) _sizeLabel,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (progressLabel != null) ...[
                      const SizedBox(height: 10),
                      if (progress != null) ...[
                        LinearProgressIndicator(
                          value: progress,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Row(
                        children: [
                          Icon(
                            Icons.bookmark_outline,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            progressLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Excluir livro',
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_stories_outlined,
              size: 72,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 20),
            Text(
              'Sua estante está vazia',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Importe livros em PDF ou EPUB do seu celular para '
              'começar a ler. O app guarda uma cópia e lembra onde '
              'você parou.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Importar livros'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoSearchResults extends StatelessWidget {
  const _NoSearchResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 56),
            const SizedBox(height: 16),
            Text(
              'Nenhum livro encontrado para "$query".',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
