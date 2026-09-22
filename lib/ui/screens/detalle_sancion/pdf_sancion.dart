import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/sancion_model.dart';
import '../../../core/services/pdf_service.dart';

/// Generación y opciones de PDF para el detalle de una sanción individual.
/// Extraído de DetalleSancionScreen (era ~420 líneas de la pantalla) para
/// que la pantalla se mantenga manejable. [sancion] es la sanción vigente
/// en el momento del tap -- la pantalla no cambia mientras se genera el
/// PDF, así que no hace falta un callback de recarga aquí.

/// Generar PDF de la sanción individual
Future<void> generarPdfSancion(BuildContext context, SancionModel sancion) async {
  try {
    // Mostrar indicador de carga
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 15),
                Text('Generando PDF...'),
              ],
            ),
          ),
        ),
      ),
    );

    // 1️⃣ CREAR COPIA DE LA SANCIÓN CON CORRECCIONES
    SancionModel sancionCorregida = sancion;

    // 2️⃣ CORREGIR NOMBRE DEL SUPERVISOR SI ES UUID
    if (sancion.supervisorId.contains('-')) {
      try {
        print('🔍 Buscando nombre del supervisor: ${sancion.supervisorId}');

        final response = await Supabase.instance.client
            .from('profiles')
            .select('full_name')
            .eq('id', sancion.supervisorId)
            .single();

        if (response['full_name'] != null) {
          // Crear nueva sanción con el nombre correcto
          sancionCorregida = sancion.copyWith(
            supervisorId: response['full_name'], // USAR NOMBRE REAL
          );
          print('✅ Supervisor corregido: ${response['full_name']}');
        }
      } catch (e) {
        print('❌ Error obteniendo nombre supervisor: $e');
        // Intentar usar un nombre por defecto
        sancionCorregida = sancion.copyWith(
          supervisorId: 'Supervisor',
        );
      }
    }

    // 3️⃣ OBTENER LA FIRMA SI EXISTE - CÓDIGO CORREGIDO
    Uint8List? firmaSancionado;

    if (sancion.firmaPath != null && sancion.firmaPath!.isNotEmpty) {
      try {
        print('🔍 Descargando firma desde: ${sancion.firmaPath}');

        // Primero intentar descargar directamente desde la URL pública
        if (sancion.firmaPath!.startsWith('http')) {
          try {
            print('📥 Descargando directamente desde URL pública...');

            final response = await http.get(Uri.parse(sancion.firmaPath!));

            if (response.statusCode == 200) {
              firmaSancionado = response.bodyBytes;
              print(
                  '✅ Firma descargada desde URL: ${firmaSancionado.length} bytes');
            } else {
              print('❌ Error HTTP: ${response.statusCode}');
            }
          } catch (e) {
            print('❌ Error descarga directa: $e');
          }
        }

        // Si no funcionó la descarga directa, intentar con Supabase Storage
        if (firmaSancionado == null) {
          String bucketName = 'sancion-signatures'; // Tu bucket real
          String filePath = sancion.firmaPath!;

          // Si es una URL completa, extraer solo el path
          if (filePath.contains('/storage/v1/object/public/')) {
            // Extraer solo la parte después del bucket
            if (filePath.contains('sancion-signatures/')) {
              filePath = filePath.split('sancion-signatures/').last;
            }
          }

          print('📦 Intentando desde Supabase Storage...');
          print('   Bucket: $bucketName');
          print('   Path: $filePath');

          try {
            final bytes = await Supabase.instance.client.storage
                .from(bucketName)
                .download(filePath);

            firmaSancionado = bytes;
            print(
                '✅ Firma descargada desde Storage: ${firmaSancionado.length} bytes');
          } catch (e) {
            print('❌ Error Storage: $e');
          }
        }
      } catch (e) {
        print('❌ Error general descargando firma: $e');
      }

      if (firmaSancionado == null) {
        print('⚠️ No se pudo descargar la firma por ningún método');
      }
    } else {
      print('⚠️ No hay firma guardada para esta sanción');
    }

    // 4️⃣ GENERAR PDF CON NOMBRE Y FIRMA CORREGIDOS
    final pdfService = PDFService.instance;
    final pdfBytes = await pdfService.generateSancionPDF(
      sancionCorregida,
      firmaSancionado: firmaSancionado, // PASAR LA FIRMA
    );

    final filename = pdfService.generateFileName(sancionCorregida);

    // Cerrar indicador de carga
    if (context.mounted) Navigator.pop(context);

    // Mostrar opciones
    if (context.mounted) {
      _showPDFOptionsDialog(context, sancion, pdfBytes, filename);
    }
  } catch (e) {
    // Cerrar indicador si está abierto
    if (context.mounted) Navigator.pop(context);

    print('❌ Error completo generando PDF: $e');
    if (context.mounted) {
      _mostrarError(context, 'Error generando PDF: $e');
    }
  }
}

/// Mostrar opciones del PDF generado
void _showPDFOptionsDialog(
    BuildContext context, SancionModel sancion, Uint8List pdfBytes, String filename) {
  showModalBottomSheet(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.of(context).size.height * 0.8,
    ),
    builder: (BuildContext dialogContext) => Container(
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Título
            Row(
              children: [
                const Icon(Icons.picture_as_pdf, color: Colors.red),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'PDF Generado Exitosamente',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Información del archivo
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Archivo: $filename',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                      fontSize: 14,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Empleado: ${sancion.empleadoNombre}',
                    style: const TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Tamaño: ${(pdfBytes.length / 1024).toStringAsFixed(1)} KB',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Opciones - Vista Previa (solo en móvil)
            if (!kIsWeb) ...[
              _buildPDFOptionTile(
                icon: Icons.visibility,
                iconColor: const Color(0xFF1E3A8A),
                title: 'Vista Previa',
                subtitle: 'Ver antes de descargar',
                onTap: () async {
                  Navigator.pop(dialogContext);
                  await PDFService.instance.previewPDF(pdfBytes, filename);
                },
              ),
              const Divider(height: 8),
            ],

            // Opción - Guardar/Descargar
            _buildPDFOptionTile(
              icon: Icons.download,
              iconColor: Colors.green,
              title: kIsWeb ? 'Descargar' : 'Guardar en Dispositivo',
              subtitle: kIsWeb
                  ? 'Descargar a tu computadora'
                  : 'Guardar en documentos',
              onTap: () async {
                Navigator.pop(dialogContext);
                await _guardarPDF(context, pdfBytes, filename);
              },
            ),

            const Divider(height: 8),

            // Opción - Compartir
            _buildPDFOptionTile(
              icon: Icons.share,
              iconColor: Colors.blue,
              title: 'Compartir',
              subtitle: 'Email, WhatsApp, etc.',
              onTap: () async {
                Navigator.pop(dialogContext);
                await _compartirPDF(context, pdfBytes, filename);
              },
            ),

            const SizedBox(height: 16),

            // Botón cerrar
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('Cerrar'),
              ),
            ),

            // Espacio adicional para el área segura en la parte inferior
            SizedBox(height: MediaQuery.of(context).viewInsets.bottom),
          ],
        ),
      ),
    ),
  );
}

/// Widget auxiliar para crear opciones del PDF de manera consistente
Widget _buildPDFOptionTile({
  required IconData icon,
  required Color iconColor,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_forward_ios,
            size: 16,
            color: Colors.grey.shade400,
          ),
        ],
      ),
    ),
  );
}

/// Guardar PDF en el dispositivo
Future<void> _guardarPDF(
    BuildContext context, Uint8List pdfBytes, String filename) async {
  try {
    final savedPath = await PDFService.instance.savePDF(pdfBytes, filename);

    if (savedPath != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(kIsWeb
                    ? '✅ PDF descargado: $filename'
                    : '✅ PDF guardado en: Documentos/$filename'),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 4),
          action: !kIsWeb
              ? SnackBarAction(
                  label: 'Ver',
                  textColor: Colors.white,
                  onPressed: () {
                    // Aquí podrías abrir el archivo o la carpeta
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Archivo guardado en carpeta Documentos'),
                        backgroundColor: Colors.blue,
                      ),
                    );
                  },
                )
              : null,
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      _mostrarError(context, 'Error guardando PDF: $e');
    }
  }
}

/// Compartir PDF
Future<void> _compartirPDF(
    BuildContext context, Uint8List pdfBytes, String filename) async {
  try {
    await PDFService.instance.sharePDF(pdfBytes, filename);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.share, color: Colors.white),
              SizedBox(width: 8),
              Flexible(
                child: Text('📤 PDF listo para compartir'),
              ),
            ],
          ),
          backgroundColor: Colors.blue,
          duration: Duration(seconds: 2),
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      _mostrarError(context, 'Error compartiendo PDF: $e');
    }
  }
}

void _mostrarError(BuildContext context, String mensaje) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const Icon(Icons.error, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(child: Text(mensaje)),
        ],
      ),
      backgroundColor: Colors.red,
      duration: const Duration(seconds: 4),
    ),
  );
}
