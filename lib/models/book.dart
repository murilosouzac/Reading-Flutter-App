/// Formatos de livro suportados pelo app.
enum BookFormat {
  pdf,
  epub;

  String get label => switch (this) {
    BookFormat.pdf => 'PDF',
    BookFormat.epub => 'EPUB',
  };

  static BookFormat? fromExtension(String extension) {
    return switch (extension.toLowerCase().replaceFirst('.', '')) {
      'pdf' => BookFormat.pdf,
      'epub' => BookFormat.epub,
      _ => null,
    };
  }

  static BookFormat fromName(String? name) {
    return BookFormat.values.firstWhere(
      (format) => format.name == name,
      orElse: () => BookFormat.pdf,
    );
  }
}

/// Ordenação da biblioteca.
enum BookSort { recentes, titulo }

/// Um livro importado para a biblioteca local.
class Book {
  const Book({
    required this.id,
    required this.title,
    required this.fileName,
    required this.filePath,
    required this.format,
    required this.importedAt,
    required this.fileSizeBytes,
    this.lastPage,
    this.totalPages,
    this.epubCfi,
    this.epubProgress,
    this.lastOpenedAt,
  });

  /// Identificador único (gerado na importação).
  final String id;

  /// Título exibido na biblioteca (derivado do nome do arquivo).
  final String title;

  /// Nome original do arquivo, ex.: `dom-casmurro.epub`.
  final String fileName;

  /// Caminho da cópia local dentro do diretório de documentos do app.
  final String filePath;

  final BookFormat format;

  final DateTime importedAt;

  final int fileSizeBytes;

  /// Última página lida (PDF, começando em 1).
  final int? lastPage;

  /// Total de páginas conhecido (PDF), quando o leitor já abriu o arquivo.
  final int? totalPages;

  /// Posição de leitura do EPUB no formato CFI (epub_view).
  final String? epubCfi;

  final DateTime? lastOpenedAt;

  /// Fração lida do EPUB (0 a 1). Campo novo e opcional no JSON.
  final double? epubProgress;

  static List<Book> sorted(List<Book> books, BookSort sort) {
    DateTime recent(Book b) => b.lastOpenedAt ?? b.importedAt;
    return List<Book>.of(books)..sort(
      (a, b) => sort == BookSort.titulo
          ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
          : recent(b).compareTo(recent(a)),
    );
  }

  bool get hasProgress {
    return switch (format) {
      BookFormat.pdf => (lastPage ?? 1) > 1,
      BookFormat.epub => epubCfi != null && epubCfi!.isNotEmpty,
    };
  }

  /// Progresso entre 0 e 1, quando dá para calcular (PDF com total conhecido).
  double? get progress {
    if (format == BookFormat.epub) return epubProgress?.clamp(0.0, 1.0);
    final page = lastPage;
    final total = totalPages;
    if (page == null || total == null || total <= 0) return null;
    return (page / total).clamp(0.0, 1.0);
  }

  /// Texto curto de progresso para a biblioteca.
  String? get progressLabel {
    return switch (format) {
      BookFormat.pdf => _pdfProgressLabel(),
      BookFormat.epub =>
        !hasProgress
            ? null
            : epubProgress == null
            ? 'Continuar leitura'
            : '${(progress! * 100).round()}% lido',
    };
  }

  String? _pdfProgressLabel() {
    final page = lastPage;
    if (page == null || page <= 1) return null;
    final total = totalPages;
    if (total != null && total > 0) {
      final percent = ((page / total) * 100).round();
      return 'Página $page de $total · $percent%';
    }
    return 'Página $page';
  }

  Book copyWith({
    String? title,
    int? lastPage,
    int? totalPages,
    String? epubCfi,
    DateTime? lastOpenedAt,
    double? epubProgress,
  }) {
    return Book(
      id: id,
      title: title ?? this.title,
      fileName: fileName,
      filePath: filePath,
      format: format,
      importedAt: importedAt,
      fileSizeBytes: fileSizeBytes,
      lastPage: lastPage ?? this.lastPage,
      totalPages: totalPages ?? this.totalPages,
      epubCfi: epubCfi ?? this.epubCfi,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      epubProgress: epubProgress ?? this.epubProgress,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'fileName': fileName,
      'filePath': filePath,
      'format': format.name,
      'importedAt': importedAt.toIso8601String(),
      'fileSizeBytes': fileSizeBytes,
      'lastPage': lastPage,
      'totalPages': totalPages,
      'epubCfi': epubCfi,
      'epubProgress': epubProgress,
      'lastOpenedAt': lastOpenedAt?.toIso8601String(),
    };
  }

  factory Book.fromJson(Map<String, dynamic> json) {
    return Book(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Sem título',
      fileName: json['fileName'] as String? ?? '',
      filePath: json['filePath'] as String? ?? '',
      format: BookFormat.fromName(json['format'] as String?),
      importedAt:
          DateTime.tryParse(json['importedAt'] as String? ?? '') ??
          DateTime.now(),
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      lastPage: (json['lastPage'] as num?)?.toInt(),
      totalPages: (json['totalPages'] as num?)?.toInt(),
      epubCfi: json['epubCfi'] as String?,
      epubProgress: (json['epubProgress'] as num?)?.toDouble(),
      lastOpenedAt: DateTime.tryParse(json['lastOpenedAt'] as String? ?? ''),
    );
  }

  /// Deriva um título legível do nome do arquivo.
  ///
  /// Ex.: `dom_casmurro-machado.pdf` -> `dom casmurro machado`.
  static String titleFromFileName(String fileName) {
    var name = fileName.trim();
    final dotIndex = name.lastIndexOf('.');
    if (dotIndex >= 0) {
      name = name.substring(0, dotIndex);
    }
    name = name.replaceAll(RegExp(r'[_-]+'), ' ');
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return 'Sem título';
    return name[0].toUpperCase() + name.substring(1);
  }
}
