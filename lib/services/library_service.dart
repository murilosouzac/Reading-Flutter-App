import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';

/// Resultado de uma importação de livros.
class ImportOutcome {
  const ImportOutcome({
    required this.books,
    required this.added,
    required this.duplicates,
    required this.errors,
  });

  /// Biblioteca completa após a importação.
  final List<Book> books;

  /// Quantidade de livros novos importados.
  final int added;

  /// Quantidade de arquivos ignorados por já existirem na biblioteca.
  final int duplicates;

  /// Mensagens de erro por arquivo que falhou.
  final List<String> errors;
}

/// Cuida da persistência da biblioteca e da importação de arquivos.
///
/// A biblioteca (metadados + progresso) fica em [SharedPreferences] como
/// JSON. Os arquivos dos livros são copiados para
/// `<documentos do app>/livros/`, para continuarem acessíveis mesmo que o
/// arquivo original seja movido ou apagado do celular.
class LibraryService {
  static const String _booksKey = 'library_books_v1';
  static const String _booksFolder = 'livros';

  Future<List<Book>> loadBooks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_booksKey);
    if (raw == null || raw.isEmpty) return <Book>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final books = decoded
          .whereType<Map<String, dynamic>>()
          .map(Book.fromJson)
          .where((book) => book.id.isNotEmpty && book.filePath.isNotEmpty)
          .toList();
      _sortBooks(books);
      return books;
    } on FormatException {
      // Guarda o conteúdo ilegível antes que um novo salvamento o apague.
      await prefs.setString('${_booksKey}_backup', raw);
      return <Book>[];
    }
  }

  Future<void> saveBooks(List<Book> books) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(books.map((book) => book.toJson()).toList());
    await prefs.setString(_booksKey, raw);
  }

  /// Abre o seletor de arquivos e importa os PDF/EPUB escolhidos.
  ///
  /// Arquivos com o mesmo nome e tamanho de um livro já importado são
  /// considerados duplicados e ignorados.
  Future<ImportOutcome> importBooks(List<Book> currentBooks) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['pdf', 'epub'],
    );

    if (picked.isEmpty) {
      return ImportOutcome(
        books: currentBooks,
        added: 0,
        duplicates: 0,
        errors: const <String>[],
      );
    }

    final books = List<Book>.of(currentBooks);
    var added = 0;
    var duplicates = 0;
    final errors = <String>[];

    final docsDir = await getApplicationDocumentsDirectory();
    final booksDir = Directory(p.join(docsDir.path, _booksFolder));
    if (!await booksDir.exists()) {
      await booksDir.create(recursive: true);
    }

    for (var i = 0; i < picked.length; i++) {
      final file = picked[i];
      File? destination;
      try {
        final extension = p.extension(file.name).toLowerCase();
        final format = BookFormat.fromExtension(extension);
        if (format == null) {
          errors.add('${file.name}: formato não suportado.');
          continue;
        }

        final pickedSize = await file.length();
        final isDuplicate = books.any(
          (book) =>
              book.fileName.toLowerCase() == file.name.toLowerCase() &&
              (pickedSize == null || book.fileSizeBytes == pickedSize),
        );
        if (isDuplicate) {
          duplicates++;
          continue;
        }

        final id = '${DateTime.now().microsecondsSinceEpoch}_$i';
        final safeName = _sanitizeFileName(file.name);
        destination = File(p.join(booksDir.path, '${id}_$safeName'));

        final sourcePath = file.path;
        if (sourcePath != null && await File(sourcePath).exists()) {
          await File(sourcePath).copy(destination.path);
        } else {
          // Sem caminho local (ex.: alguns provedores de nuvem), lê os
          // bytes pelo próprio file_picker e grava a cópia.
          final bytes = await file.readAsBytes();
          await destination.writeAsBytes(bytes, flush: true);
        }

        final copiedSize = await destination.length();
        books.add(
          Book(
            id: id,
            title: Book.titleFromFileName(file.name),
            fileName: file.name,
            filePath: destination.path,
            format: format,
            importedAt: DateTime.now(),
            fileSizeBytes: copiedSize,
          ),
        );
        added++;
      } catch (_) {
        // Não deixa uma cópia pela metade ocupando espaço.
        try {
          if (destination != null && await destination.exists()) {
            await destination.delete();
          }
        } catch (_) {
          // Limpeza opcional; o erro de importação já é reportado abaixo.
        }
        errors.add('${file.name}: não foi possível importar.');
      }
    }

    _sortBooks(books);
    if (added > 0) {
      await saveBooks(books);
    }

    return ImportOutcome(
      books: books,
      added: added,
      duplicates: duplicates,
      errors: errors,
    );
  }

  /// Apaga a cópia local do livro. O registro deve ser removido da lista
  /// e persistido por quem chama.
  Future<void> deleteBookFile(Book book) async {
    final file = File(book.filePath);
    if (await file.exists()) {
      await file.delete();
    }
    final locations = File('${book.filePath}.locations');
    if (await locations.exists()) await locations.delete();
  }

  void _sortBooks(List<Book> books) {
    books.sort((a, b) {
      final aDate = a.lastOpenedAt ?? a.importedAt;
      final bDate = b.lastOpenedAt ?? b.importedAt;
      return bDate.compareTo(aDate);
    });
  }

  String _sanitizeFileName(String fileName) {
    final sanitized = fileName.replaceAll(RegExp(r'[^\w.\- ]+'), '_');
    return sanitized.trim().isEmpty ? 'livro' : sanitized.trim();
  }
}
