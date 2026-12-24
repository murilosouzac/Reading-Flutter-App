# Reading Flutter App 📚

App mobile em Flutter, em português, para ler livros **PDF** e **EPUB**
importados do próprio celular — com biblioteca, progresso de leitura salvo
e temas para ler confortável em qualquer luz.

## O que o app faz

- **Biblioteca**: lista os livros importados com título (derivado do nome do
  arquivo), formato, data de importação, tamanho e progresso de leitura.
- **Busca** por título e estado vazio amigável.
- **Importação** de vários arquivos `.pdf`/`.epub` de uma vez pelo seletor
  de arquivos do sistema. Cada livro é **copiado** para o diretório de
  documentos do app, então continua acessível mesmo se o original for
  movido ou apagado. Arquivos com mesmo nome e tamanho são tratados como
  duplicados e ignorados.
- **Leitor de PDF** (pacote `pdfrx`): reabre na última página lida e mostra
  "Página X de Y" com barra de progresso.
- **Leitor de EPUB** (pacote `flutter_epub_viewer`, epub.js em WebView):
  reabre na posição salva (CFI),
  tem sumário, ajuste de tamanho da fonte e temas claro, escuro e sépia.
- **Excluir livro** apaga o registro e a cópia local (com confirmação). O
  arquivo original no celular não é afetado.
- Biblioteca, progresso e preferências de leitura ficam salvos localmente
  com `shared_preferences`. Nada é enviado para a internet.

## Estrutura do projeto

```
lib/
  main.dart                        # tema Material 3, locale pt-BR
  models/
    book.dart                      # modelo do livro + serialização JSON
  services/
    library_service.dart           # importar, copiar, persistir, excluir
  screens/
    library_screen.dart            # biblioteca, busca, importar, excluir
    pdf_reader_screen.dart         # leitor PDF (pdfrx)
    epub_reader_screen.dart        # leitor EPUB (flutter_epub_viewer)
test/
  book_test.dart                   # testes do modelo (sem plugins nativos)
```

> Este pacote contém só o código-fonte Dart. As pastas de plataforma
> (`android/`, `ios/`) são geradas pelo Flutter, como explicado abaixo.

## Como rodar

Pré-requisitos: [Flutter SDK](https://docs.flutter.dev/get-started/install)
instalado e um celular Android (ou emulador) configurado
(`flutter doctor` sem erros relevantes).

### 1. Gerar a pasta da plataforma (Android)

Na pasta do projeto, gere um projeto temporário e copie a pasta `android/`
dele. Esse caminho evita que o `flutter create .` sobrescreva o
`pubspec.yaml`, o `lib/` ou este README:

```bash
git clone https://github.com/murilosouzac/Reading-Flutter-App.git
cd Reading-Flutter-App
flutter create --platforms=android --project-name leitor_livros leitor_temp
cp -r leitor_temp/android .
rm -rf leitor_temp
```

No Windows (PowerShell), o equivalente é:

```powershell
flutter create --platforms=android --project-name leitor_livros leitor_temp
Copy-Item -Recurse leitor_temp\android .
Remove-Item -Recurse leitor_temp
```

Para iOS, o processo é o mesmo com `--platforms=ios` (requer um Mac com
Xcode para compilar).

### 2. Baixar as dependências

```bash
flutter pub get
```

### 3. Rodar no celular

Com o celular conectado (depuração USB ativada) ou um emulador aberto:

```bash
flutter run
```

### 4. (Opcional) Gerar o APK

```bash
flutter build apk --release
```

O APK fica em `build/app/outputs/flutter-apk/app-release.apk`.

### Testes e análise

```bash
flutter analyze
flutter test
```

## Permissões e notas de plataforma

- **Nenhuma permissão de armazenamento é pedida.** A importação usa o
  seletor de arquivos do sistema (Storage Access Framework no Android),
  então o app só acessa os arquivos que você escolher.
- Os livros importados ficam na área privada do app
  (`<documentos do app>/livros/`). Desinstalar o app apaga essas cópias e
  o progresso salvo.
- Se o build reclamar de `minSdk`/`compileSdk` por causa de algum plugin
  (`pdfrx`, `file_picker`), ajuste os valores em
  `android/app/build.gradle.kts` (ou `build.gradle`, em projetos mais
  antigos) para os mínimos pedidos na mensagem de erro — com um Flutter
  recente, os padrões gerados costumam funcionar sem ajuste.
- O nome exibido do app vem do projeto gerado ("leitor_livros"). Para
  trocar, edite `android:label` em
  `android/app/src/main/AndroidManifest.xml`.

## Dependências principais

| Pacote | Uso |
| --- | --- |
| `file_picker` (^13.0.0) | Selecionar PDF/EPUB do aparelho |
| `path_provider` | Diretório de documentos do app |
| `shared_preferences` | Biblioteca, progresso e preferências |
| `path` | Manipulação de caminhos de arquivo |
| `flutter_epub_viewer` (^2.2.0) | Renderização do EPUB (epub.js/WebView), posição via CFI |
| `pdfrx` (^2.4.6) | Renderização do PDF (PDFium) |

## Roadmap

- [ ] Capa e metadados reais do livro (título/autor do EPUB e do PDF)
- [ ] Marcadores e anotações
- [ ] Busca dentro do livro
- [ ] Estatísticas de leitura (tempo, páginas por dia, meta diária)
- [ ] Sincronização da biblioteca entre aparelhos
- [ ] Pastas de plataforma (`android/`) versionadas e APK em Releases

## Limitações conhecidas

- **Sem DRM**: EPUBs protegidos (ex.: comprados com DRM da Amazon/Adobe) e
  PDFs com senha não abrem — o app mostra uma mensagem de erro.
- O **título** vem do nome do arquivo, não dos metadados internos do
  livro; não há capa real, só um bloco colorido com o formato.
- O EPUB é renderizado pelo **epub.js dentro de uma WebView**
  (`flutter_epub_viewer`). O arquivo local é servido ao viewer por um
  servidor local (no Android, as requisições da WebView são respondidas
  pelo próprio app, sem abrir porta nem precisar de configuração de
  tráfego em texto claro), então o livro não é carregado inteiro em
  memória. Scripts embutidos no livro não são executados.
- A posição do EPUB é salva por **CFI** a cada virada de página (com um
  pequeno debounce) e ao sair da tela. Em EPUBs malformados, a
  restauração pode voltar ao início do capítulo.
- Ao mudar **fonte/tema** do EPUB durante a leitura, a página é
  reorganizada e pode haver um pequeno salto de parágrafo.
- O percentual de progresso do EPUB ainda não é exibido na biblioteca
  (só "Continuar leitura"); o leitor já recebe esse valor do viewer.
- Sem sincronização entre aparelhos, sem marcadores/anotações e sem busca
  dentro do livro — são bons próximos passos.
- Este código foi entregue como código-fonte e revisado estaticamente;
  rode `flutter analyze` e teste num aparelho real após gerar a plataforma,
  pois versões novas dos plugins podem exigir ajustes pontuais.
