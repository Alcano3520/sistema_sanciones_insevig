import 'package:flutter/material.dart';
import 'package:signature/signature.dart';

/// Sección de firma del sancionado (muestra la firma existente, o el pad
/// para dibujar una nueva). Extraído de EditSancionScreen (era
/// `_buildFirmaSection`, ~90 líneas de la pantalla). CreateSancionScreen
/// también lo usa pasando `firmaExistente: null` (nunca hay firma previa
/// al crear) -- su rama del pad era byte a byte idéntica a esta.
Widget buildFirmaSection(
  BuildContext context, {
  required String? firmaExistente,
  required SignatureController signatureController,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Firma del Sancionado',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Color(0xFF1E3A8A),
        ),
      ),
      const SizedBox(height: 12),

      // Mostrar firma existente si la hay
      if (firmaExistente != null && signatureController.isEmpty) ...[
        Container(
          height: 150,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
            color: Colors.white,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              firmaExistente,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.draw, size: 48, color: Colors.grey),
                    Text('Firma no disponible'),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    '💡 Dibuje una nueva firma para reemplazar la existente'),
                backgroundColor: Colors.blue,
              ),
            );
          },
          icon: const Icon(Icons.edit),
          label: const Text('Modificar Firma'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue,
            foregroundColor: Colors.white,
          ),
        ),
      ] else ...[
        // Pad de firma
        Container(
          height: 200,
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(12),
            color: Colors.white,
          ),
          child: Signature(
            controller: signatureController,
            backgroundColor: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: () => signatureController.clear(),
          icon: const Icon(Icons.clear),
          label: const Text('Limpiar Firma'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orange,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    ],
  );
}
