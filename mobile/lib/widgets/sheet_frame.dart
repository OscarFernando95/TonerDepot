import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'clay_icon_badge.dart';
import 'clay_surface.dart';
import 'detail_kit.dart';

/// Abre una hoja inferior con el estilo de la app, sin meterse bajo la barra de estado.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.canvasBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: builder,
  );
}

IconData inventoryCategoryIcon(String category) => switch (category) {
  'Toner' => Icons.print_outlined,
  'Repuesto' => Icons.build_outlined,
  _ => Icons.inventory_2_outlined,
};

/// Cabecera de una hoja: icono, título, explicación y botón de cerrar.
class SheetHeader extends StatelessWidget {
  const SheetHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.canClose = true,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool canClose;

  @override
  Widget build(BuildContext context) {
    // Con el teclado abierto se oculta la explicación para dejar sitio a los campos.
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        children: [
          ClayIconBadge(
            icon: icon,
            color: AppColors.signalBlue,
            size: 44,
            iconSize: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (!compact)
                  Text(
                    description,
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12.5,
                      height: 1.3,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            icon: const Icon(Icons.close),
            onPressed: canClose ? () => Navigator.of(context).pop() : null,
          ),
        ],
      ),
    );
  }
}

/// Marco de un formulario en hoja: cabecera fija, campos con scroll y botón principal siempre visible sobre el
/// teclado.
class SheetForm extends StatelessWidget {
  const SheetForm({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.children,
    required this.error,
    required this.pending,
    required this.submitting,
    required this.onSubmit,
    required this.submitLabel,
  });

  final IconData icon;
  final String title;
  final String description;
  final List<Widget> children;

  /// Error devuelto por el servidor al enviar.
  final String? error;

  /// Qué falta para poder enviar; null = listo.
  final String? pending;
  final bool submitting;
  final VoidCallback onSubmit;
  final String submitLabel;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: media.viewInsets.bottom + media.padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetHeader(
            icon: icon,
            title: title,
            description: description,
            canClose: !submitting,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  NoteBox(
                    icon: Icons.error_outline,
                    color: AppColors.signalRed,
                    text: error!,
                  ),
                  const SizedBox(height: 8),
                ] else if (pending != null) ...[
                  Text(
                    pending!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: pending == null && !submitting ? onSubmit : null,
                    child: submitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(submitLabel),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Marco de una hoja para elegir de una lista con búsqueda: cabecera, buscador y resultados.
class SearchSheetFrame extends StatelessWidget {
  const SearchSheetFrame({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.controller,
    required this.onChanged,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String description;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  /// Filas de resultados; vacío = "Sin resultados.".
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: media.viewInsets.bottom + media.padding.bottom,
      ),
      child: SizedBox(
        height: media.size.height * 0.75,
        child: Column(
          children: [
            SheetHeader(icon: icon, title: title, description: description),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                decoration: const InputDecoration(
                  labelText: 'Buscar por nombre',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            SizedBox(
              height: 4,
              child: loading && children.isNotEmpty
                  ? const LinearProgressIndicator()
                  : null,
            ),
            Expanded(child: _results()),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (loading && children.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          NoteBox(
            icon: Icons.error_outline,
            color: AppColors.signalRed,
            text: error!,
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: children.isEmpty
          ? const [EmptyHint(icon: Icons.search_off, text: 'Sin resultados.')]
          : children,
    );
  }
}

/// Fila de resultado de un [SearchSheetFrame]. Sin [onTap] se ve apagada y no se puede elegir.
class PickerCard extends StatelessWidget {
  const PickerCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = AppColors.signalBlue,
    this.trailing,
    this.footer,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color accent;
  final Widget? trailing;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClayIconBadge(icon: icon, color: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: onTap == null ? AppColors.inkSecondary : null,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                ?footer,
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing ?? const Icon(Icons.chevron_right, color: AppColors.neutral),
        ],
      ),
    );
  }
}
