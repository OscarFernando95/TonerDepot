import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import 'clay_surface.dart';

/// Recuerda, por pantalla, si el listado se ve en tarjetas o en lista compacta, y lo entrega a [builder].
class ViewModeBuilder extends StatefulWidget {
  const ViewModeBuilder({
    super.key,
    required this.screen,
    required this.builder,
  });

  final String screen;
  final Widget Function(BuildContext context, bool compact, VoidCallback toggle)
  builder;

  @override
  State<ViewModeBuilder> createState() => _ViewModeBuilderState();
}

class _ViewModeBuilderState extends State<ViewModeBuilder> {
  bool _compact = false;

  String get _key => 'toner.view.${widget.screen}';

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getBool(_key) ?? false;
      if (mounted && saved != _compact) setState(() => _compact = saved);
    } catch (e) {
      debugPrint('ViewModeBuilder: no se pudo leer la preferencia: $e');
    }
  }

  Future<void> _toggle() async {
    setState(() => _compact = !_compact);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_key, _compact);
    } catch (e) {
      debugPrint('ViewModeBuilder: no se pudo guardar la preferencia: $e');
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _compact, _toggle);
}

/// Botón para alternar; el icono muestra a qué vista se pasa.
class ViewModeButton extends StatelessWidget {
  const ViewModeButton({
    super.key,
    required this.compact,
    required this.onPressed,
  });

  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        compact ? Icons.grid_view_outlined : Icons.view_list_outlined,
        size: 20,
      ),
      label: Text(compact ? 'Ver tarjetas' : 'Ver lista'),
    );
  }
}

/// Fila de la vista de lista: franja de color, título, datos en una línea y estado.
class CompactRow extends StatelessWidget {
  const CompactRow({
    super.key,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final Color accent;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      trailing,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de lista para tarjetas que traen acciones: al tocarla se despliega la tarjeta completa, así la vista
/// compacta no esconde ningún botón.
class ExpandableCompactRow extends StatefulWidget {
  const ExpandableCompactRow({
    super.key,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.card,
    this.initiallyExpanded = false,
  });

  final Color accent;
  final String title;
  final String subtitle;
  final Widget trailing;
  final Widget card;
  final bool initiallyExpanded;

  @override
  State<ExpandableCompactRow> createState() => _ExpandableCompactRowState();
}

class _ExpandableCompactRowState extends State<ExpandableCompactRow> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return CompactRow(
        accent: widget.accent,
        title: widget.title,
        subtitle: widget.subtitle,
        trailing: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: widget.trailing,
              ),
            ),
            const Icon(Icons.expand_more, color: AppColors.inkSecondary),
          ],
        ),
        onTap: () => setState(() => _expanded = true),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.card,
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() => _expanded = false),
            icon: const Icon(Icons.expand_less, size: 20),
            label: const Text('Ocultar'),
          ),
        ),
      ],
    );
  }
}

/// El botón de alternar alineado a la derecha, encima del listado.
class ViewModeBar extends StatelessWidget {
  const ViewModeBar({
    super.key,
    required this.compact,
    required this.onPressed,
  });

  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Align(
      alignment: Alignment.centerRight,
      child: ViewModeButton(compact: compact, onPressed: onPressed),
    ),
  );
}
