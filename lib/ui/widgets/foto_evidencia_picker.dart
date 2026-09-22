import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/offline/sancion_repository.dart';

/// Selección, validación y compresión de la foto de evidencia.
/// Extraído de EditSancionScreen y CreateSancionScreen (tenían
/// `_tomarFoto` + helpers duplicados byte a byte, ~205 líneas cada una) --
/// compartido en `lib/ui/widgets/` porque ambas pantallas lo necesitan
/// idéntico. No necesita leer el estado actual de la pantalla -- solo
/// reporta los cambios vía los 2 callbacks.
Future<void> tomarFoto(
  BuildContext context, {
  required void Function(bool) onProcesandoChanged,
  required void Function(File) onFotoSeleccionada,
}) async {
  try {
    onProcesandoChanged(true);

    final picker = ImagePicker();
    XFile? foto;

    // 🔥 DETECTAR PLATAFORMA
    if (kIsWeb) {
      // EN WEB: Seleccionar archivo
      foto = await picker.pickImage(
        source: ImageSource.gallery, // Galería en web
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );

      if (foto != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Flexible(
                  child: Text('📸 Imagen seleccionada correctamente'),
                ),
              ],
            ),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      // EN MÓVIL: Mostrar opciones
      final ImageSource? source = await _showImageSourceDialog(context);

      if (source != null) {
        foto = await picker.pickImage(
          source: source,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
        );
      }
    }

    if (foto != null && context.mounted) {
      // Mostrar indicador de procesamiento
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              ),
              SizedBox(width: 12),
              Flexible(
                child: Text('📸 Procesando y optimizando imagen...'),
              ),
            ],
          ),
          backgroundColor: Colors.blue,
          duration: Duration(seconds: 3),
        ),
      );

      // Convertir XFile a File
      final file = File(foto.path);

      // Pre-validar la imagen
      final sancionRepository = SancionRepository.instance;
      final validation = await sancionRepository.validateImage(file);

      if (validation['valid']) {
        final info = validation['info'] as Map<String, dynamic>;
        final needsCompression = validation['needsCompression'] as bool;
        final originalSize = info['size'] ?? 0;
        final estimatedSize =
            validation['estimatedCompressedSize'] ?? originalSize;

        onFotoSeleccionada(file);

        if (context.mounted) {
          // Mostrar información de optimización
          if (needsCompression) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.compress, color: Colors.white, size: 16),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text('🎯 Imagen optimizada automáticamente',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('📊 Original: ${_formatBytes(originalSize)}',
                        style: const TextStyle(fontSize: 12)),
                    Text('📉 Optimizada: ~${_formatBytes(estimatedSize)}',
                        style: const TextStyle(fontSize: 12)),
                    Text(
                        '💾 Ahorro: ~${((originalSize - estimatedSize) / originalSize * 100).round()}%',
                        style: const TextStyle(fontSize: 12)),
                  ],
                ),
                backgroundColor: Colors.green,
                duration: const Duration(seconds: 4),
                behavior: SnackBarBehavior.floating,
              ),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.white),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text('✅ Imagen agregada (ya optimizada)'),
                    ),
                  ],
                ),
                backgroundColor: Colors.green,
                duration: Duration(seconds: 2),
              ),
            );
          }
        }
      } else {
        // Error de validación
        if (!context.mounted) return;
        _mostrarError(context, 'Error procesando imagen: ${validation['error']}');
      }
    }
  } catch (e) {
    if (!context.mounted) return;
    _mostrarError(context, 'Error al seleccionar imagen: $e');
  } finally {
    onProcesandoChanged(false);
  }
}

/// Mostrar opciones de origen de imagen en móvil
Future<ImageSource?> _showImageSourceDialog(BuildContext context) async {
  return showModalBottomSheet<ImageSource>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Seleccionar imagen',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          ListTile(
            leading: const Icon(Icons.camera_alt, color: Color(0xFF1E3A8A)),
            title: const Text('Tomar foto'),
            subtitle: const Text('Usar la cámara del dispositivo'),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library, color: Color(0xFF1E3A8A)),
            title: const Text('Seleccionar de galería'),
            subtitle: const Text('Elegir una imagen existente'),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          const SizedBox(height: 20),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    ),
  );
}

/// Formatear bytes en unidades legibles
String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const suffixes = ['B', 'KB', 'MB', 'GB'];
  var i = (bytes.bitLength - 1) ~/ 10;
  return '${(bytes / (1 << (i * 10))).toStringAsFixed(1)} ${suffixes[i]}';
}

void _mostrarError(BuildContext context, String mensaje) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(child: Text('❌ $mensaje')),
        ],
      ),
      backgroundColor: Colors.red,
    ),
  );
}
