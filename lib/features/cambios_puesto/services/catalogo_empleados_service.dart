import 'dart:async';
import '../../../core/config/supabase_config.dart';

/// Catálogo de empleados/departamentos/turnos para el formulario de
/// coordinador, construido en vivo desde la tabla `empleados`
/// (proyecto empleados-insevig, `SupabaseConfig.empleadosClient`).
///
/// Port fiel de `web_cambios_puesto/app.py`: `buscar_empleados`,
/// `departamento_seccion_map`, `_quitar_sueldo`,
/// `DEPARTAMENTOS_EXCLUIDOS_COORDINADOR`.
class EmpleadoSugerido {
  final String nombre;
  final String cedula;
  final String departamento;
  final String seccion; // sin sueldo
  const EmpleadoSugerido({
    required this.nombre,
    required this.cedula,
    required this.departamento,
    required this.seccion,
  });
}

/// Una opción de turno dentro de un departamento: etiqueta limpia (sin
/// sueldo, lo que ve/manda el coordinador) + código real (cod_seccion),
/// que puede venir vacío si no se pudo resolver.
class TurnoOpcion {
  final String etiqueta;
  final String codigo;
  const TurnoOpcion({required this.etiqueta, required this.codigo});
}

class CatalogoEmpleadosService {
  /// Departamentos (BD.nomdep) que en realidad son cargos administrativos o
  /// jerarquía de coordinación/supervisión, no un puesto real asignable a un
  /// empleado de campo. Copiado literal de DEPARTAMENTOS_EXCLUIDOS_COORDINADOR
  /// en app.py (confirmado con el usuario 2026-09-15).
  static const Set<String> departamentosExcluidos = {
    'ADMINISTRATIVO-CHOFER', 'ADMINISTRATIVO-CONTABILIDAD', 'ADMINISTRATIVO-LOGIST',
    'ADMINISTRATIVO-MANT', 'ADMINISTRATIVO-OPERAC', 'ADMINISTRATIVO-POLIGRAFIA',
    'ADMINISTRATIVO-SECRET', 'ADMINISTRATIVO-SELECC', 'ADMINISTRATIVO-SISTEMAS',
    'ADMINISTRATIVO-TTHH', 'ADMINSTRATIVO',
    'OPERACIONES',
    'OPERACIONES CAMARONERAS EXPOCULTIVOS CHURUTE SUPERV',
    'OPERACIONES CAMARONERAS IPSP COSTA COORD AUX',
    'OPERACIONES CAMARONERAS IPSP COSTA COORD J8',
    'OPERACIONES CAMARONERAS IPSP SUR COORD J11',
    'OPERACIONES CAMARONERAS OMARSA COORD AUX',
    'OPERACIONES CAMARONERAS OMARSA COORD J12',
    'OPERACIONES CAMARONERAS PROMARISCO COORD J7',
    'OPERACIONES CUSTODIAS EXPORQUILSA COORD',
    'OPERACIONES CUSTODIAS EXPORQUILSA COORD AUX',
    'OPERACIONES CUSTODIAS OMARSA COORD AUX DELTA 2',
    'OPERACIONES CUSTODIAS OMARSA COORD AUX VEHIC',
    'OPERACIONES CUSTODIAS OMARSA COORD DELTA 1',
    'OPERACIONES CUSTODIAS PROMARISCO COORD',
    'OPERACIONES CUSTODIAS PROMARISCO COORD AUX',
    'OPERACIONES CUSTODIO SKRETTING COORD J10',
    'OPERACIONES CUSTODIO TOTALSEAFOOD COORD',
    'OPERACIONES FLUVIAL COORD',
    'OPERACIONES FLUVIAL COORD AUX',
    'OPERACIONES PTOS FIJOS COORD DURAN J5',
    'OPERACIONES PTOS FIJOS COORD J4 VIA A LA COSTA',
    'OPERACIONES PTOS FIJOS COORD VIGIA GRAL PROV',
    'OPERACIONES PTOS FIJOS SUPERV DURAN B6 NOCT',
    'OPERACIONES PTOS FIJOS SUPERV GAMMA 30',
    'OPERACIONES PTOS FIJOS SUPERV PROV EL ORO',
    'OPERACIONES PTOS FIJOS SUPERV PROV PENINSULA',
    'OPERACIONES PTOS FIJOS SUPERV PROV PLAYAS',
    'OPERACIONES PTOS FIJOS SUPERV PROV TRONCAL',
    'OPERACIONES PTOS FIJOS SUPERV RUTA SAMBORONDON',
    'OPERACIONES PTOS FIJOS SUPERV S/F B11',
    'OPERACIONES PTOS FIJOS SUPERV SUR B2',
    'OPERACIONES PTOS FIJOS SUPERV VIA A LA COSTA B5 NOCT',
    'OPERACIONES PTOS FIJOS SUPERV ZONA COMERCIAL B3',
    'OPERACIONES PTOS FIJOS SUPERV ZONA GRAL B4',
    'OPERACIONES PTOS FIJOS SUPERV ZONA RIBERA NOCT',
    'OPERACIONES PTOS MARCACION SUPERV TUTIS',
  };

  /// Quita el sueldo pegado al texto de una sección
  /// (ej. "12H6D $901 INC-FR ADEPASA (2026)" -> "12H6D INC-FR ADEPASA (2026)").
  static String quitarSueldo(String texto) {
    final limpio = texto.replaceAll(RegExp(r'\$[\d.,]+'), '');
    return limpio.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'^-+|-+$'), '').trim();
  }

  List<Map<String, dynamic>>? _empleadosActivosCache;
  Map<String, List<TurnoOpcion>>? _mapaDeptoTurnoCache;

  Future<List<Map<String, dynamic>>> _empleadosActivos() async {
    if (_empleadosActivosCache != null) return _empleadosActivosCache!;
    final client = SupabaseConfig.empleadosClient;
    final todos = <Map<String, dynamic>>[];
    var desde = 0;
    const pageSize = 1000;
    while (true) {
      final pagina = await client
          .from('empleados')
          .select('nombres_completos,cedula,nomdep,seccion,cod_seccion,estado')
          .eq('estado', 'ACT')
          .range(desde, desde + pageSize - 1);
      todos.addAll(List<Map<String, dynamic>>.from(pagina));
      if (pagina.length < pageSize) break;
      desde += pageSize;
    }
    _empleadosActivosCache = todos;
    return todos;
  }

  /// Autocompletado en vivo: nombre -> cédula/departamento/turno actuales.
  /// Solo dispara con 3+ caracteres. Límite 15 resultados.
  Future<List<EmpleadoSugerido>> buscarEmpleados(String q) async {
    final texto = q.trim();
    if (texto.length < 3) return [];
    try {
      final response = await SupabaseConfig.empleadosClient
          .from('empleados')
          .select('nombres_completos,cedula,nomdep,seccion')
          .eq('estado', 'ACT')
          .ilike('nombres_completos', '%$texto%')
          .limit(15);
      return List<Map<String, dynamic>>.from(response).map((r) {
        var cedula = (r['cedula'] as String? ?? '').trim();
        if (cedula.endsWith('.0')) cedula = cedula.substring(0, cedula.length - 2);
        cedula = cedula.replaceAll(RegExp(r'\D'), '');
        if (cedula.isNotEmpty) cedula = cedula.padLeft(10, '0');
        return EmpleadoSugerido(
          nombre: r['nombres_completos'] as String? ?? '',
          cedula: cedula,
          departamento: r['nomdep'] as String? ?? '',
          seccion: quitarSueldo(r['seccion'] as String? ?? ''),
        );
      }).toList();
    } catch (e) {
      print('❌ Error buscando empleados: $e');
      return [];
    }
  }

  /// nomdep -> lista de {etiqueta sin sueldo, codigo} de sus turnos. Solo de
  /// empleados activos, excluyendo cargos administrativos/coordinación.
  /// Cacheado en memoria (equivalente a departamento_seccion_map con TTL,
  /// simplificado a cache de por vida de la app -- se puede forzar recarga).
  Future<Map<String, List<TurnoOpcion>>> getMapaDepartamentoTurno({bool forzarRecarga = false}) async {
    if (_mapaDeptoTurnoCache != null && !forzarRecarga) return _mapaDeptoTurnoCache!;
    try {
      final filas = await _empleadosActivos();
      // dep -> etiqueta_limpia -> codigo (primer codigo visto para esa etiqueta)
      final mapaBruto = <String, Map<String, String>>{};
      for (final r in filas) {
        final dep = r['nomdep'] as String?;
        final sec = r['seccion'] as String?;
        final cod = r['cod_seccion'] as String? ?? '';
        if (dep == null || dep.isEmpty || sec == null || sec.isEmpty) continue;
        if (departamentosExcluidos.contains(dep)) continue;
        final etiqueta = quitarSueldo(sec);
        final porDepto = mapaBruto.putIfAbsent(dep, () => {});
        porDepto.putIfAbsent(etiqueta, () => cod);
      }
      final resultado = <String, List<TurnoOpcion>>{};
      for (final entry in mapaBruto.entries) {
        final etiquetas = entry.value.keys.toList()..sort();
        resultado[entry.key] = etiquetas
            .map((e) => TurnoOpcion(etiqueta: e, codigo: entry.value[e] ?? ''))
            .toList();
      }
      _mapaDeptoTurnoCache = resultado;
      return resultado;
    } catch (e) {
      print('❌ Error construyendo mapa departamento-turno: $e');
      return {};
    }
  }
}
