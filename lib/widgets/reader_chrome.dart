import 'package:flutter/material.dart';

/// Barras sobrepostas ao leitor. Ficam por cima do conteúdo (sem
/// redimensioná-lo), para o livro não repaginar ao mostrar/esconder.
class ReaderChrome extends StatelessWidget {
  const ReaderChrome({
    super.key,
    required this.visible,
    required this.child,
    required this.top,
    required this.bottom,
  });

  final ValueNotifier<bool> visible;
  final Widget child;
  final Widget top;
  final Widget bottom;

  Widget _bar(Alignment alignment, Offset hidden, Widget bar) {
    return Align(
      alignment: alignment,
      child: ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, show, __) => IgnorePointer(
          ignoring: !show,
          child: ExcludeSemantics(
            excluding: !show,
            child: AnimatedSlide(
              offset: show ? Offset.zero : hidden,
              duration: const Duration(milliseconds: 180),
              child: bar,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: child),
        _bar(
          Alignment.topCenter,
          const Offset(0, -1),
          // Fora do Scaffold.appBar, o AppBar ocupa toda a altura
          // disponível; por isso a altura precisa ser fixada aqui.
          SizedBox(
            height: MediaQuery.paddingOf(context).top + kToolbarHeight,
            child: top,
          ),
        ),
        _bar(Alignment.bottomCenter, const Offset(0, 1), bottom),
      ],
    );
  }
}
