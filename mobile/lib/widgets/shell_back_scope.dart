import 'package:flutter/material.dart';

/// Retroceso entre módulos. Los módulos del menú se abren reemplazando la pantalla (`go`), sin apilarse, así que
/// aquí se recuerda el recorrido: el botón de la barra y el del teléfono vuelven al módulo anterior y, agotado el
/// recorrido, al de inicio. Solo en inicio el botón del teléfono sale de la app.
class ShellBackScope extends StatefulWidget {
  const ShellBackScope({
    super.key,
    required this.path,
    required this.homePath,
    required this.onNavigate,
    required this.builder,
    this.onBackIntercept,
  });

  final String path;
  final String homePath;
  final ValueChanged<String> onNavigate;

  /// Si devuelve true, el retroceso ya se resolvió (por ejemplo, cerrando el menú lateral).
  final bool Function()? onBackIntercept;

  /// `goBack` es null cuando no hay a dónde volver.
  final Widget Function(BuildContext context, VoidCallback? goBack) builder;

  @override
  State<ShellBackScope> createState() => _ShellBackScopeState();
}

class _ShellBackScopeState extends State<ShellBackScope> {
  late final List<String> _history = [widget.path];

  @override
  void didUpdateWidget(covariant ShellBackScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path == _history.last) return;
    // Volver al inicio empieza un recorrido nuevo.
    if (widget.path == widget.homePath) _history.clear();
    _history.add(widget.path);
  }

  void _goBack() {
    if (_history.length > 1) _history.removeLast();
    final target = _history.length > 1 || _history.last != widget.path
        ? _history.last
        : widget.homePath;
    widget.onNavigate(target);
  }

  @override
  Widget build(BuildContext context) {
    final canGoBack = widget.path != widget.homePath;
    return PopScope(
      canPop: !canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (widget.onBackIntercept?.call() ?? false) return;
        _goBack();
      },
      child: widget.builder(context, canGoBack ? _goBack : null),
    );
  }
}
