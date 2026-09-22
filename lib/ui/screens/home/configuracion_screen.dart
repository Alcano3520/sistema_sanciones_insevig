import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/offline/offline_manager.dart';

/// Pantalla de Configuración, extraída de HomeScreen (era ~120 líneas
/// dentro de `_mostrarConfiguracion`). Los 3 callbacks reproducen
/// exactamente el patrón original: la pantalla se cierra (pop) y RECIÉN
/// AHÍ se dispara la acción sobre el contexto de HomeScreen (por eso son
/// callbacks del caller, no lógica propia de este widget).
class ConfiguracionScreen extends StatelessWidget {
  final VoidCallback onVerCacheDetallado;
  final VoidCallback onTestOffline;
  final VoidCallback onTestPersistencia;

  const ConfiguracionScreen({
    super.key,
    required this.onVerCacheDetallado,
    required this.onTestOffline,
    required this.onTestPersistencia,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuración'),
        backgroundColor: const Color(0xFF1E3A8A),
      ),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'Herramientas de Sistema',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1E3A8A),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.storage, color: Colors.orange),
            title: const Text('Estado del Cache Offline'),
            subtitle: FutureBuilder<int>(
              future: Future.value(
                  OfflineManager.instance.database.getEmpleados().length),
              builder: (context, snapshot) {
                return Text('${snapshot.data ?? 0} empleados guardados');
              },
            ),
            onTap: () {
              Navigator.pop(context);
              onVerCacheDetallado();
            },
          ),
          ListTile(
            leading: const Icon(Icons.sync, color: Colors.blue),
            title: const Text('Sincronizar Datos'),
            subtitle: const Text('Forzar sincronización con servidor'),
            onTap: () async {
              Navigator.pop(context);
              final success = await OfflineManager.instance.syncNow();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(success
                      ? '✅ Sincronización completada'
                      : '❌ Error al sincronizar'),
                  backgroundColor: success ? Colors.green : Colors.red,
                ),
              );
            },
          ),
          if (kDebugMode) ...[
            const Divider(),
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                'Herramientas de Desarrollo',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.purple,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bug_report, color: Colors.purple),
              title: const Text('Test Modo Offline'),
              subtitle: const Text('Verificar funcionamiento offline'),
              onTap: () {
                Navigator.pop(context);
                onTestOffline();
              },
            ),
            ListTile(
              leading: const Icon(Icons.save, color: Colors.orange),
              title: const Text('Test de Persistencia'),
              subtitle: const Text('Verificar guardado de datos'),
              onTap: () {
                Navigator.pop(context);
                onTestPersistencia();
              },
            ),
          ],
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'Información',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1E3A8A),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Acerca de'),
            subtitle: const Text('Sistema de Sanciones v1.0.0'),
            trailing: const Text('INSEVIG', style: TextStyle(color: Colors.grey)),
          ),
          ListTile(
            leading: const Icon(Icons.developer_mode),
            title: const Text('Desarrollado por'),
            subtitle: const Text('Pereira Systems'),
            trailing: const Text('2025', style: TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );
  }
}
