import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_config.dart';
import '../models/cambio_puesto_model.dart';
import '../models/sec_turno_model.dart';
import '../models/coordinador_permiso_model.dart';

/// Servicio del módulo "Cambios de Puesto" — mismo proyecto Supabase que
/// sanciones (sistema-sanciones-insevig), tablas `cambios_puesto`,
/// `sec_turnos`, `coordinador_permisos`.
class CambioPuestoService {
  SupabaseClient get _supabase => SupabaseConfig.sancionesClient;

  static const int _pageSize = 1000;

  /// PostgREST limita cada request a 1000 filas -- pagina con .range() hasta
  /// traer todo. Ver mismo patrón en SancionService._fetchAllPaged.
  Future<List<Map<String, dynamic>>> _fetchAllPaged(
    PostgrestTransformBuilder<PostgrestList> Function() buildQuery, {
    int pageSize = _pageSize,
  }) async {
    final todas = <Map<String, dynamic>>[];
    var desde = 0;
    while (true) {
      final pagina = await buildQuery().range(desde, desde + pageSize - 1);
      todas.addAll(pagina);
      if (pagina.length < pageSize) break;
      desde += pageSize;
    }
    return todas;
  }

  // ==========================================
  // 📋 CATÁLOGO DE TURNOS
  // ==========================================

  List<SecTurnoModel>? _cacheTurnos;
  List<SecTurnoModel>? _cacheTurnosConSueldo;

  /// Catálogo de turnos SIN el sueldo embebido en el nombre (vista
  /// `sec_turnos_publico`). Es la que deben usar las pantallas de
  /// coordinador -- nunca `getTurnosConSueldo`.
  Future<List<SecTurnoModel>> getTurnos({bool forzarRecarga = false}) async {
    if (_cacheTurnos != null && !forzarRecarga) return _cacheTurnos!;
    try {
      final response = await _fetchAllPaged(
        () => _supabase.from('sec_turnos_publico').select().eq('activo', true).order('codigo'),
      );
      _cacheTurnos = response.map((m) => SecTurnoModel.fromMap(m)).toList();
      return _cacheTurnos!;
    } catch (e) {
      print('❌ Error obteniendo turnos: $e');
      return [];
    }
  }

  /// Catálogo de turnos con el nombre CRUDO (incluye sueldo). Solo para
  /// pantallas de RRHH/gerencia -- la tabla base `sec_turnos` está
  /// restringida por RLS a esos roles, así que esto falla (lista vacía)
  /// si lo llama un coordinador.
  Future<List<SecTurnoModel>> getTurnosConSueldo({bool forzarRecarga = false}) async {
    if (_cacheTurnosConSueldo != null && !forzarRecarga) return _cacheTurnosConSueldo!;
    try {
      final response = await _fetchAllPaged(
        () => _supabase.from('sec_turnos').select().eq('activo', true).order('codigo'),
      );
      _cacheTurnosConSueldo = response.map((m) => SecTurnoModel.fromMap(m)).toList();
      return _cacheTurnosConSueldo!;
    } catch (e) {
      print('❌ Error obteniendo turnos (RRHH): $e');
      return [];
    }
  }

  Future<SecTurnoModel?> getTurnoPorCodigo(String codigo) async {
    final turnos = await getTurnos();
    for (final t in turnos) {
      if (t.codigo == codigo) return t;
    }
    return null;
  }

  // ==========================================
  // 🔐 PERMISOS DE COORDINADOR
  // ==========================================

  Future<CoordinadorPermisoModel?> getPermisoDeCoordinador(String profileId) async {
    try {
      final response = await _supabase
          .from('coordinador_permisos')
          .select()
          .eq('profile_id', profileId)
          .eq('activo', true)
          .maybeSingle();
      if (response == null) return null;
      return CoordinadorPermisoModel.fromMap(response);
    } catch (e) {
      print('❌ Error obteniendo permisos de coordinador: $e');
      return null;
    }
  }

  // ==========================================
  // ✍️ CRUD DE CAMBIOS
  // ==========================================

  Future<String?> crearCambio(CambioPuestoModel cambio) async {
    try {
      print('🔍 Creando cambio de puesto para ${cambio.empleadoNombre ?? cambio.empleadoCod}...');
      final response = await _supabase
          .from('cambios_puesto')
          .insert(cambio.toInsertMap())
          .select()
          .single();
      print('✅ Cambio de puesto creado: id ${response['id']}');
      return response['id'].toString();
    } catch (e) {
      print('❌ Error creando cambio de puesto: $e');
      return null;
    }
  }

  Future<bool> actualizarCambio(int id, Map<String, dynamic> cambios) async {
    try {
      await _supabase.from('cambios_puesto').update(cambios).eq('id', id);
      print('✅ Cambio de puesto $id actualizado');
      return true;
    } catch (e) {
      print('❌ Error actualizando cambio de puesto $id: $e');
      return false;
    }
  }

  Future<bool> eliminarCambio(int id) async {
    try {
      await _supabase.from('cambios_puesto').delete().eq('id', id);
      print('✅ Cambio de puesto $id eliminado');
      return true;
    } catch (e) {
      print('❌ Error eliminando cambio de puesto $id: $e');
      return false;
    }
  }

  /// Cambios creados por un coordinador específico (RLS ya limita esto del
  /// lado del servidor, pero filtramos explícito para no depender solo de RLS).
  Future<List<CambioPuestoModel>> getMisCambios(String supervisorId) async {
    try {
      final response = await _fetchAllPaged(
        () => _supabase
            .from('cambios_puesto')
            .select()
            .eq('supervisor_id', supervisorId)
            .order('created_at', ascending: false),
      );
      return response.map((m) => CambioPuestoModel.fromMap(m)).toList();
    } catch (e) {
      print('❌ Error obteniendo mis cambios de puesto: $e');
      return [];
    }
  }

  /// Cambios del mismo período para el mismo empleado (por código, o por
  /// cédula si el código es un placeholder tipo SIN_COD) -- usado por el
  /// motor de horas para agrupar todos los tramos del mes.
  Future<List<CambioPuestoModel>> getCambiosDelPeriodo({
    required String periodo,
    String? empleadoCod,
    String? cedula,
  }) async {
    try {
      final response = await _fetchAllPaged(
        () => _supabase.from('cambios_puesto').select().eq('periodo', periodo).order('fecha_cambio'),
      );
      final todos = response.map((m) => CambioPuestoModel.fromMap(m)).toList();
      if (empleadoCod == null && cedula == null) return todos;
      return todos.where((c) {
        final matchCod = empleadoCod != null && empleadoCod.isNotEmpty && c.empleadoCod == empleadoCod;
        final matchCedula = cedula != null && cedula.isNotEmpty && c.cedula == cedula;
        return matchCod || matchCedula;
      }).toList();
    } catch (e) {
      print('❌ Error obteniendo cambios del período $periodo: $e');
      return [];
    }
  }

  /// Todos los cambios (RRHH/gerencia).
  Future<List<CambioPuestoModel>> getTodos({bool soloPendientes = false}) async {
    try {
      final response = await _fetchAllPaged(
        () {
          var q = _supabase.from('cambios_puesto').select();
          if (soloPendientes) q = q.eq('procesado', false);
          return q.order('created_at', ascending: false);
        },
      );
      return response.map((m) => CambioPuestoModel.fromMap(m)).toList();
    } catch (e) {
      print('❌ Error obteniendo todos los cambios de puesto: $e');
      return [];
    }
  }

  // ==========================================
  // ✅ PROCESAMIENTO (RRHH)
  // ==========================================

  Future<bool> procesarCambio(
    int id, {
    required String procesadoPor,
    String? observacionRrhh,
    String? reporteHoras,
    String? turnoAnteriorCodCorregido,
    String? turnoNuevoCodCorregido,
  }) async {
    try {
      final update = <String, dynamic>{
        'procesado': true,
        'procesado_por': procesadoPor,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (observacionRrhh != null) update['observacion_rrhh'] = observacionRrhh;
      if (reporteHoras != null) update['reporte_horas'] = reporteHoras;
      if (turnoAnteriorCodCorregido != null) update['turno_anterior_cod'] = turnoAnteriorCodCorregido;
      if (turnoNuevoCodCorregido != null) update['turno_nuevo_cod'] = turnoNuevoCodCorregido;

      await _supabase.from('cambios_puesto').update(update).eq('id', id);
      print('✅ Cambio de puesto $id procesado por $procesadoPor');
      return true;
    } catch (e) {
      print('❌ Error procesando cambio de puesto $id: $e');
      return false;
    }
  }

  // ==========================================
  // 🔑 LOGIN LEGADO DE RRHH
  // ==========================================

  /// Login legado de RRHH (username + password). Usa la función RPC
  /// `rrhh_login`, que valida server-side (SECURITY DEFINER) sin exponer
  /// nunca el password_hash al cliente.
  Future<Map<String, dynamic>?> loginRrhh(String username, String password) async {
    try {
      final response = await _supabase.rpc('rrhh_login', params: {
        'p_username': username,
        'p_password': password,
      });
      final rows = response as List;
      if (rows.isEmpty) return null;
      return rows.first as Map<String, dynamic>;
    } catch (e) {
      print('❌ Error en login RRHH: $e');
      return null;
    }
  }
}
