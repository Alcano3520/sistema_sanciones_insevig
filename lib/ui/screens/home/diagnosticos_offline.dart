import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/empleado_repository.dart';
import '../../../core/offline/offline_manager.dart';

/// Herramientas de diagnóstico offline (solo visibles en kDebugMode desde
/// la pantalla de Configuración). Extraídas de HomeScreen (era ~215 líneas
/// de la pantalla) para que la pantalla se mantenga manejable.

/// Test de persistencia Hive: guarda un valor, lo relee y muestra el
/// resultado. [onValorActualizado] refleja el nuevo valor (o `null` al
/// limpiar) de vuelta en el estado de HomeScreen.
Future<void> testPersistencia(
  BuildContext context, {
  required String? valorActual,
  required void Function(String?) onValorActualizado,
}) async {
  if (kIsWeb) return;

  try {
    final testId = 'test_${DateTime.now().millisecondsSinceEpoch}';

    final box = await Hive.openBox('test_persistence');
    await box.put('test_key', testId);
    await box.flush();

    print('✅ Guardado: $testId');

    final saved = box.get('test_key');
    print('📖 Leído inmediatamente: $saved');

    onValorActualizado(testId);

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('🧪 Test de Persistencia'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Prueba de persistencia Hive:',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('💾 Nuevo valor guardado:\n$testId'),
            const SizedBox(height: 8),
            if (valorActual != null && valorActual != testId)
              Text('📖 Valor anterior:\n$valorActual',
                  style: const TextStyle(color: Colors.green)),
            const SizedBox(height: 16),
            const Text(
              '🔄 Cierra completamente la app y vuelve a abrir para verificar que el valor persiste.',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await box.delete('test_key');
              await box.flush();
              onValorActualizado(null);
              if (!context.mounted) return;
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('🧹 Valor de test eliminado'),
                  backgroundColor: Colors.orange,
                ),
              );
            },
            child: const Text('Limpiar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  } catch (e) {
    print('❌ Error en test de persistencia: $e');
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('❌ Error: $e'),
        backgroundColor: Colors.red,
      ),
    );
  }
}

/// Test del modo offline: corre una búsqueda de empleados contra el cache
/// local y muestra un resumen del estado.
Future<void> runOfflineTest(
  BuildContext context, {
  required EmpleadoRepository empleadoRepository,
}) async {
  print('\n🧪 TEST MODO OFFLINE:');

  final offline = OfflineManager.instance;
  print('📊 Stats: ${offline.getOfflineStats()}');

  final connectivity = ConnectivityService.instance;
  print('📡 Conectividad: ${connectivity.isConnected}');

  print('\n🔍 Probando búsqueda offline...');
  try {
    final empleados = await empleadoRepository.searchEmpleados('a');
    print('✅ Resultados: ${empleados.length} empleados');
    if (empleados.isNotEmpty) {
      print(
          '   Primeros 3: ${empleados.take(3).map((e) => e.displayName).join(", ")}');
    }
  } catch (e) {
    print('❌ Error en búsqueda: $e');
  }

  final db = offline.database;
  final cached = db.getEmpleados();
  print('\n💾 En cache local:');
  print('   - Total: ${cached.length}');
  if (cached.isNotEmpty) {
    print(
        '   - Primeros 3: ${cached.take(3).map((e) => e.displayName).join(", ")}');
  }

  if (!context.mounted) return;
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('🧪 Test Offline'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('📦 Cache: ${cached.length} empleados'),
            Text(
                '🔍 Búsqueda "a": ${cached.where((e) => e.displayName.toLowerCase().contains('a')).length} resultados'),
            Text(
                '📡 Conectividad: ${connectivity.isConnected ? "ONLINE" : "OFFLINE"}'),
            const Divider(),
            const Text('Estadísticas completas:',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...offline.getOfflineStats().entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('${e.key}: ${e.value}',
                      style: const TextStyle(fontSize: 12)),
                )),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            verificarCacheDetallado(context);
            Navigator.pop(context);
          },
          child: const Text('Ver más detalles'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
}

/// Vuelca al log una verificación detallada del cache local y muestra un
/// resumen en un SnackBar.
void verificarCacheDetallado(BuildContext context) {
  final offline = OfflineManager.instance;

  print('\n📊 VERIFICACIÓN DETALLADA DEL CACHE:');
  print('╔══════════════════════════════════════════════════════════╗');

  final todosEmpleados = offline.database.getEmpleados();
  print('📦 Total empleados en cache: ${todosEmpleados.length}');

  print('\n👥 Primeros 5 empleados en cache:');
  todosEmpleados.take(5).forEach((emp) {
    print('   ${emp.cod} - ${emp.displayName} - ${emp.nomdep ?? "Sin dept"}');
  });

  print('\n🔍 Búsqueda manual de "vera":');
  final testVera = offline.database.searchEmpleados('vera');
  print('   Encontrados: ${testVera.length}');
  if (testVera.isNotEmpty) {
    testVera.take(3).forEach((emp) {
      print(
          '   ✓ ${emp.displayName} (${emp.cod}) - ${emp.nomcargo ?? "Sin cargo"}');
    });
  }

  print('\n🔍 Búsqueda manual de "zambrano":');
  final testZambrano = offline.database.searchEmpleados('zambrano');
  print('   Encontrados: ${testZambrano.length}');
  if (testZambrano.isNotEmpty) {
    testZambrano.take(3).forEach((emp) {
      print('   ✓ ${emp.displayName} (${emp.cod})');
    });
  }

  print('\n📈 Estadísticas del cache:');
  final stats = offline.getOfflineStats();
  stats.forEach((key, value) {
    print('   $key: $value');
  });

  print('╚══════════════════════════════════════════════════════════╝\n');

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        'Cache verificado: ${todosEmpleados.length} empleados\n'
        'Búsqueda "vera": ${testVera.length} resultados\n'
        'Ver consola para detalles completos',
      ),
      duration: const Duration(seconds: 4),
      backgroundColor: Colors.blue,
      action: SnackBarAction(
        label: 'OK',
        textColor: Colors.white,
        onPressed: () {},
      ),
    ),
  );
}
