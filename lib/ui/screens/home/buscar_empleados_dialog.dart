import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/empleado_search_field.dart';

/// Diálogo de búsqueda de empleados, extraído de HomeScreen (era
/// `_searchEmployees`, ~110 líneas de la pantalla). Completamente
/// autocontenido -- no depende de nada del State de HomeScreen.
void mostrarBuscarEmpleados(BuildContext context) {
  showDialog(
    context: context,
    builder: (context) => Dialog(
      child: Container(
        width: MediaQuery.of(context).size.width * 0.9,
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '🔍 Buscar Empleados',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: EmpleadoSearchField(
                onEmpleadoSelected: (empleado) {
                  Navigator.pop(context);
                  // Mostrar información del empleado con opción de copiar
                  showDialog(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              empleado.displayName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          // Botón de copiar
                          IconButton(
                            icon: const Icon(Icons.copy, size: 20),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: empleado.infoCompleta),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      '✅ Información copiada al portapapeles'),
                                  duration: Duration(seconds: 2),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            },
                            tooltip: 'Copiar información',
                          ),
                        ],
                      ),
                      content: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Información seleccionable
                            SelectableText(
                              empleado.infoCompleta,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton.icon(
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Copiar'),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: empleado.infoCompleta),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('✅ Información copiada'),
                                duration: Duration(seconds: 1),
                                backgroundColor: Colors.green,
                              ),
                            );
                          },
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cerrar'),
                        ),
                      ],
                    ),
                  );
                },
                hintText: 'Buscar por nombre, cédula o código...',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
