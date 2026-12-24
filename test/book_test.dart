import 'package:flutter_test/flutter_test.dart';
import 'package:leitor_livros/models/book.dart';

void main() {
  group('Book', () {
    test('serializa e desserializa mantendo os dados', () {
      final book = Book(
        id: '123_0',
        title: 'Dom casmurro',
        fileName: 'dom-casmurro.epub',
        filePath: '/documentos/livros/123_0_dom-casmurro.epub',
        format: BookFormat.epub,
        importedAt: DateTime(2026, 12, 24, 16, 58),
        fileSizeBytes: 2048,
        epubCfi: 'epubcfi(/6/6[chapter-2]!/4/2/1612)',
        lastOpenedAt: DateTime(2026, 12, 24, 17, 30),
      );

      final restored = Book.fromJson(book.toJson());

      expect(restored.id, book.id);
      expect(restored.title, book.title);
      expect(restored.fileName, book.fileName);
      expect(restored.filePath, book.filePath);
      expect(restored.format, BookFormat.epub);
      expect(restored.importedAt, book.importedAt);
      expect(restored.fileSizeBytes, book.fileSizeBytes);
      expect(restored.epubCfi, book.epubCfi);
      expect(restored.lastOpenedAt, book.lastOpenedAt);
      expect(restored.hasProgress, isTrue);
      expect(restored.progressLabel, 'Continuar leitura');
    });

    test('calcula o progresso do PDF', () {
      final book = Book(
        id: '1',
        title: 'Livro',
        fileName: 'livro.pdf',
        filePath: '/documentos/livros/livro.pdf',
        format: BookFormat.pdf,
        importedAt: DateTime(2026, 1, 1),
        fileSizeBytes: 1024,
        lastPage: 50,
        totalPages: 200,
      );

      expect(book.progress, 0.25);
      expect(book.progressLabel, 'Página 50 de 200 · 25%');
    });

    test('mostra o progresso do EPUB e ordena por título', () {
      Book make(String title) => Book(
        id: title,
        title: title,
        fileName: '$title.epub',
        filePath: '/$title.epub',
        format: BookFormat.epub,
        importedAt: DateTime(2026),
        fileSizeBytes: 1,
      );
      final read = make('b').copyWith(epubCfi: 'x', epubProgress: 0.4);
      expect(Book.fromJson(read.toJson()).progressLabel, '40% lido');
      final sorted = Book.sorted([read, make('a')], BookSort.titulo);
      expect(sorted.first.title, 'a');
    });

    test('deriva o título do nome do arquivo', () {
      expect(
        Book.titleFromFileName('dom_casmurro-machado.pdf'),
        'Dom casmurro machado',
      );
      expect(Book.titleFromFileName('livro.epub'), 'Livro');
      expect(Book.titleFromFileName('.pdf'), 'Sem título');
    });

    test('reconhece formatos pela extensão', () {
      expect(BookFormat.fromExtension('.pdf'), BookFormat.pdf);
      expect(BookFormat.fromExtension('EPUB'), BookFormat.epub);
      expect(BookFormat.fromExtension('.txt'), isNull);
    });
  });
}
