import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_theme.dart';
import 'clay_surface.dart';

/// Bloque del check-out: icono, título y una marca de "listo" u "obligatorio".
class CheckoutSection extends StatelessWidget {
  const CheckoutSection({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.required = false,
    this.done = false,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final bool required;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClaySurface(
        padding: const EdgeInsets.all(14),
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: AppColors.signalBlue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (done)
                  const Icon(
                    Icons.check_circle,
                    size: 20,
                    color: AppColors.signalBlue,
                    semanticLabel: 'Listo',
                  )
                else if (required)
                  const Text(
                    'Obligatorio',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalAmber,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Una de dos o tres opciones grandes y excluyentes (¿quedó terminado?, unidades o insumos).
class CheckoutChoice extends StatelessWidget {
  const CheckoutChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.signalBlue : AppColors.inkSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            color: selected ? AppColors.signalBlueWash : null,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.signalBlue : AppColors.neutralSoft,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Recuadro para tomar una foto; una vez tomada la muestra, y se vuelve a tocar para repetirla.
class PhotoTile extends StatefulWidget {
  const PhotoTile({
    super.key,
    required this.photo,
    required this.label,
    required this.onTap,
  });

  final XFile? photo;
  final String label;
  final VoidCallback onTap;

  @override
  State<PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends State<PhotoTile> {
  Future<Uint8List>? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.photo?.readAsBytes();
  }

  @override
  void didUpdateWidget(PhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo?.path != widget.photo?.path) {
      _bytes = widget.photo?.readAsBytes();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.photo == null ? widget.label : 'Cambiar ${widget.label}',
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 132,
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.signalBlueWash,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.neutralSoft),
          ),
          child: widget.photo == null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.photo_camera_outlined,
                      size: 30,
                      color: AppColors.signalBlue,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    FutureBuilder<Uint8List>(
                      future: _bytes,
                      builder: (context, snapshot) {
                        final bytes = snapshot.data;
                        if (bytes == null) {
                          return const Center(
                            child: Icon(
                              Icons.image_outlined,
                              color: AppColors.inkSecondary,
                            ),
                          );
                        }
                        return Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                          cacheWidth: 900,
                        );
                      },
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.inkPrimary.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'Cambiar foto',
                          style: TextStyle(color: Colors.white, fontSize: 12),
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
