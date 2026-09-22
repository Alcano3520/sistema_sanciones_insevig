import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/sancion_model.dart';
import '../../../core/offline/sancion_repository.dart';
import '../../../core/providers/auth_provider.dart';
import '../../widgets/aprobacion_gerencia_dialog.dart';
import '../../widgets/revision_rrhh_dialog.dart';

/// Flujo de aprobación jerárquica (Gerencia -> RRHH) del historial de
/// sanciones. Extraído de HistorialSancionesScreen (era ~210 líneas de la
/// pantalla) para que la pantalla se mantenga manejable. [onRecargar] es
/// la recarga inteligente de la pantalla (queda en el State porque hace
/// setState); estas funciones solo la invocan tras un cambio exitoso.

/// Mostrar diálogo de aprobación para gerencia
void mostrarDialogoAprobacionGerencia(
  BuildContext context,
  SancionModel sancion, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) {
  showDialog(
    context: context,
    builder: (context) => AprobacionGerenciaDialog(
      sancion: sancion,
      onApprove: (codigo, comentario) => _aprobarConCodigoGerencia(
        context,
        sancion,
        codigo,
        comentario,
        sancionRepository: sancionRepository,
        onRecargar: onRecargar,
      ),
      onReject: (comentario) => _rechazarConComentarioGerencia(
        context,
        sancion,
        comentario,
        sancionRepository: sancionRepository,
        onRecargar: onRecargar,
      ),
    ),
  );
}

/// Aprobar sanción con código de descuento
Future<void> _aprobarConCodigoGerencia(
  BuildContext context,
  SancionModel sancion,
  String codigo,
  String comentario, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) async {
  try {
    print('👔 Iniciando aprobación: ${sancion.id} con código $codigo');

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final userId = authProvider.currentUser!.id;

    final success = await sancionRepository.aprobarConCodigoGerencia(
      sancion.id,
      codigo,
      comentario,
      userId,
    );

    if (success && context.mounted) {
      print('✅ Aprobación exitosa, iniciando recarga...');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text('✅ Sanción aprobada con código $codigo'),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 1), // ✅ Más rápido
        ),
      );

      // ✅ RECARGA INMEDIATA Y ESPECÍFICA
      await onRecargar();

      print('🎉 Proceso de aprobación completado');
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('❌ Error aprobando sanción'),
          backgroundColor: Colors.red,
        ),
      );
    }
  } catch (e) {
    print('❌ Error en aprobación: $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

/// Rechazar sanción con comentario (gerencia)
Future<void> _rechazarConComentarioGerencia(
  BuildContext context,
  SancionModel sancion,
  String comentario, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) async {
  try {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final userId = authProvider.currentUser!.id;

    final success = await sancionRepository.changeStatus(
      sancion.id,
      'rechazado',
      comentarios: comentario,
      reviewedBy: userId,
    );

    if (success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.cancel, color: Colors.white),
              SizedBox(width: 8),
              Flexible(
                child: Text('❌ Sanción rechazada por gerencia'),
              ),
            ],
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 2), // ✅ Reducido para fluidez
        ),
      );

      // ✅ AUTO-ACTUALIZACIÓN INTELIGENTE
      await onRecargar();
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

/// Rechazar sanción rápida (gerencia)
Future<void> rechazarSancionGerencia(
  BuildContext context,
  SancionModel sancion, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) async {
  final comentario = await _showComentarioDialog(
    context,
    'Rechazar Sanción',
    'Motivo del rechazo (obligatorio):',
    'Explique por qué se rechaza esta sanción...',
  );

  if (comentario != null && comentario.isNotEmpty && context.mounted) {
    await _rechazarConComentarioGerencia(
      context,
      sancion,
      comentario,
      sancionRepository: sancionRepository,
      onRecargar: onRecargar,
    );
  }
}

/// Mostrar diálogo de revisión para RRHH
void mostrarDialogoRevisionRrhh(
  BuildContext context,
  SancionModel sancion, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) {
  showDialog(
    context: context,
    builder: (context) => RevisionRrhhDialog(
      sancion: sancion,
      onRevision: (accion, comentariosRrhh, nuevosComentariosGerencia) =>
          _procesarRevisionRrhh(
        context,
        sancion,
        accion,
        comentariosRrhh ?? '',
        nuevosComentariosGerencia,
        sancionRepository: sancionRepository,
        onRecargar: onRecargar,
      ),
    ),
  );
}

/// Procesar revisión RRHH
Future<void> _procesarRevisionRrhh(
  BuildContext context,
  SancionModel sancion,
  String accion,
  String comentariosRrhh,
  String? nuevosComentariosGerencia, {
  required SancionRepository sancionRepository,
  required Future<void> Function() onRecargar,
}) async {
  try {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final userId = authProvider.currentUser!.id;

    final success = await sancionRepository.revisionRrhh(
      sancion.id,
      accion,
      comentariosRrhh,
      userId,
      nuevosComentariosGerencia: nuevosComentariosGerencia,
    );

    if (success && context.mounted) {
      String mensaje;
      switch (accion) {
        case 'confirmar':
          mensaje = '✅ Decisión gerencia confirmada por RRHH';
          break;
        case 'modificar':
          mensaje = '✏️ Decisión gerencia modificada por RRHH';
          break;
        case 'anular':
          mensaje = '❌ Sanción anulada por RRHH';
          break;
        case 'procesar':
          mensaje = '📋 Sanción procesada por RRHH';
          break;
        default:
          mensaje = '✅ Revisión RRHH completada';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(mensaje),
          backgroundColor: accion == 'anular' ? Colors.red : Colors.green,
          duration: const Duration(seconds: 2), // ✅ Reducido para fluidez
        ),
      );

      // ✅ AUTO-ACTUALIZACIÓN INTELIGENTE
      await onRecargar();
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error en revisión RRHH: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

/// Diálogo genérico para comentarios
Future<String?> _showComentarioDialog(
  BuildContext context,
  String title,
  String label,
  String hint,
) async {
  final controller = TextEditingController();

  return await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Confirmar'),
        ),
      ],
    ),
  );
}
