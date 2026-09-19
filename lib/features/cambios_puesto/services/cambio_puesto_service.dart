import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_config.dart';
import '../models/cambio_puesto_model.dart';
import '../models/sec_turno_model.dart';
import '../models/coordinador_permiso_model.dart';

/// Servicio del módulo "Cambios de Puesto".
///
/// Los cambios en sí (crear/editar/eliminar/listar/procesar) viven en
/// `Cambios_nov_cambios`, proyecto **empleados-insevig** -- es la tabla que
/// YA usan en producción las apps Flask (coordinador, Render) y Reflex
/// (RRHH, servidor NAS). Esta app NO tiene backend propio, así que no puede
/// tocar esa tabla directo (RLS ahí solo permite service_role): todo pasa
/// por la Edge Function `cambios-puesto` (desplegada en empleados-insevig),
/// que verifica identidad server-side y aplica las mismas reglas de negocio
/// que `web_cambios_puesto/app.py` (ver comentarios en el código de la
/// función). Nunca se expone el service_role key al cliente.
///
/// El catálogo de turnos (`sec_turnos`/`sec_turnos_publico`) y los permisos
/// de coordinador (`coordinador_permisos`) sí siguen en sistema-sanciones-
/// insevig -- eso es propio de esta app, no del sistema legado.
class CambioPuestoService {
  SupabaseClient get _supabase => SupabaseConfig.sancionesClient;

  static const String _empleadosUrl = 'https://buzcapcwmksasrtjofae.supabase.co';
  static const String _empleadosAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJ1emNhcGN3bWtzYXNydGpvZmFlIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NDk5OTY4MzcsImV4cCI6MjA2NTU3MjgzN30.RjxEf5JmhoxfHL6QoncwHM5smQaoWq9ipVlrK_i2mPA';
  static const String _funcionUrl = '$_empleadosUrl/functions/v1/cambios-puesto';

  static const int _pageSize = 1000;

  /// PostgREST limita cada request a 1000 filas -- pagina con .range() hasta
  /// traer todo. Ver mismo patrón en SancionService._fetchAllPaged. Sigue
  /// usándose para el catálogo de turnos y permisos (esos sí en Supabase
  /// directo, sistema-sanciones-insevig).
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

  /// Llama a la Edge Function `cambios-puesto`. [bearer] es el access token
  /// de la sesión Supabase Auth del coordinador (sistema-sanciones-insevig);
  /// null para acciones de RRHH (esas se autorizan con rrhh_username/rol en
  /// el body, ver la función).
  Future<Map<String, dynamic>> _llamarFuncion(
    String accion,
    Map<String, dynamic> body, {
    String? bearer,
  }) async {
    final response = await http.post(
      Uri.parse(_funcionUrl),
      headers: {
        'Content-Type': 'application/json',
        'apikey': _empleadosAnonKey,
        if (bearer != null) 'Authorization': 'Bearer $bearer',
      },
      body: jsonEncode({'action': accion, ...body}),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw Exception(data['error'] ?? 'Error ${response.statusCode}');
    }
    return data;
  }

  String? get _coordinadorBearer => _supabase.auth.currentSession?.accessToken;

  /// Payload común para crear/editar: mapea el modelo Dart a lo que espera
  /// la Edge Function (etiquetas sin sueldo -- ella resuelve el texto real
  /// y el código server-side, el cliente nunca los calcula).
  Map<String, dynamic> _payloadCambio(CambioPuestoModel c) => {
        'empleado_nombre': c.empleadoNombre,
        'empleado_cod': c.empleadoCod,
        'cedula': c.cedula,
        'periodo': c.periodo,
        'fecha_cambio': c.fechaCambio.toIso8601String().split('T')[0],
        'departamento_anterior': c.departamentoAnterior,
        'turno_anterior_etiqueta': c.turnoAnteriorTexto,
        'turno_anterior_manual': c.turnoAnteriorCod == null && c.turnoAnteriorTexto != null,
        'departamento_nuevo': c.departamentoNuevo,
        'turno_nuevo_etiqueta': c.turnoNuevoTexto,
        'turno_nuevo_manual': c.turnoNuevoCod == null && c.turnoNuevoTexto != null,
        'motivo': c.motivo,
        'observaciones': c.observaciones,
        'fecha_hasta': c.fechaHasta?.toIso8601String().split('T')[0],
        'cobertura': c.cobertura,
      };

  // ==========================================
  // 📋 CATÁLOGO DE TURNOS (sistema-sanciones-insevig, propio de esta app)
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
  // 🔐 PERMISOS DE COORDINADOR (sistema-sanciones-insevig, propio de esta app)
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
  // ✍️ CRUD DE CAMBIOS (Cambios_nov_cambios vía Edge Function)
  // ==========================================

  Future<String?> crearCambio(CambioPuestoModel cambio) async {
    try {
      print('🔍 Creando cambio de puesto para ${cambio.empleadoNombre ?? cambio.empleadoCod}...');
      final bearer = _coordinadorBearer;
      if (bearer == null) {
        print('❌ No hay sesión activa para crear el cambio');
        return null;
      }
      final data = await _llamarFuncion('crear', _payloadCambio(cambio), bearer: bearer);
      final id = data['row']?['id'];
      print('✅ Cambio de puesto creado: id $id');
      return id?.toString();
    } catch (e) {
      print('❌ Error creando cambio de puesto: $e');
      return null;
    }
  }

  /// [cambios] debe traer los mismos campos que produce `_payloadCambio`
  /// (las pantallas actuales llaman esto con `cambio.toInsertMap()` -- ver
  /// nota en el modelo; aceptamos ambas formas mapeando lo que reconozcamos).
  Future<bool> actualizarCambio(int id, Map<String, dynamic> cambios) async {
    try {
      final bearer = _coordinadorBearer;
      if (bearer == null) return false;
      await _llamarFuncion('editar', {'id': id, ..._normalizarPayloadEdicion(cambios)}, bearer: bearer);
      print('✅ Cambio de puesto $id actualizado');
      return true;
    } catch (e) {
      print('❌ Error actualizando cambio de puesto $id: $e');
      return false;
    }
  }

  /// Traduce claves del esquema renombrado (turno_anterior_cod, etc, que
  /// puede seguir usando alguna pantalla vieja) al payload que espera la
  /// Edge Function. Si ya vienen con los nombres nuevos (departamento_*,
  /// turno_*_etiqueta) se pasan tal cual.
  Map<String, dynamic> _normalizarPayloadEdicion(Map<String, dynamic> m) {
    final out = <String, dynamic>{};
    for (final entry in m.entries) {
      switch (entry.key) {
        case 'departamento_anterior':
        case 'departamento_nuevo':
        case 'motivo':
        case 'observaciones':
        case 'fecha_hasta':
        case 'cobertura':
        case 'empleado_nombre':
        case 'empleado_cod':
        case 'cedula':
        case 'fecha_cambio':
          out[entry.key] = entry.value;
          break;
        case 'turno_anterior_texto':
          out['turno_anterior_etiqueta'] = entry.value;
          break;
        case 'turno_nuevo_texto':
          out['turno_nuevo_etiqueta'] = entry.value;
          break;
        default:
          // Campos calculados por el servidor (turno_*_cod, ids, etc.) -- ignorar.
          break;
      }
    }
    return out;
  }

  Future<bool> eliminarCambio(int id) async {
    try {
      final bearer = _coordinadorBearer;
      if (bearer == null) return false;
      await _llamarFuncion('eliminar', {'id': id}, bearer: bearer);
      print('✅ Cambio de puesto $id eliminado');
      return true;
    } catch (e) {
      print('❌ Error eliminando cambio de puesto $id: $e');
      return false;
    }
  }

  /// Cambios del coordinador actual (la Edge Function ya filtra por su
  /// propio supervisor_nombre resuelto server-side -- [supervisorId] queda
  /// solo por compatibilidad de firma, no se usa para filtrar).
  Future<List<CambioPuestoModel>> getMisCambios(String supervisorId) async {
    try {
      final bearer = _coordinadorBearer;
      if (bearer == null) return [];
      final data = await _llamarFuncion('listar_mis', {}, bearer: bearer);
      final rows = (data['rows'] as List?) ?? [];
      return rows.map((m) => CambioPuestoModel.fromMap(m as Map<String, dynamic>)).toList();
    } catch (e) {
      print('❌ Error obteniendo mis cambios de puesto: $e');
      return [];
    }
  }

  /// Cambios del mismo período para el mismo empleado (por código, o por
  /// cédula si el código es un placeholder tipo SIN_COD) -- usado por el
  /// motor de horas para agrupar todos los tramos del mes. RRHH ve todo,
  /// así que se apoya en `getTodos` (requiere rol RRHH del lado de quien
  /// llama esta función).
  Future<List<CambioPuestoModel>> getCambiosDelPeriodo({
    required String periodo,
    String? empleadoCod,
    String? cedula,
    String rrhhUsername = '',
    String rrhhRol = 'rrhh',
  }) async {
    try {
      final todos = await getTodos(rrhhUsername: rrhhUsername, rrhhRol: rrhhRol);
      final delPeriodo = todos.where((c) => c.periodo == periodo).toList();
      if ((empleadoCod == null || empleadoCod.isEmpty) && (cedula == null || cedula.isEmpty)) {
        return delPeriodo;
      }
      return delPeriodo.where((c) {
        final matchCod = empleadoCod != null && empleadoCod.isNotEmpty && c.empleadoCod == empleadoCod;
        final matchCedula = cedula != null && cedula.isNotEmpty && c.cedula == cedula;
        return matchCod || matchCedula;
      }).toList();
    } catch (e) {
      print('❌ Error obteniendo cambios del período $periodo: $e');
      return [];
    }
  }

  /// Todos los cambios (RRHH/gerencia). Requiere el username/rol devueltos
  /// por `loginRrhh` -- la Edge Function los usa para autorizar (mismo nivel
  /// de confianza que la sesión de Flask tras el login).
  Future<List<CambioPuestoModel>> getTodos({
    bool soloPendientes = false,
    String rrhhUsername = '',
    String rrhhRol = 'rrhh',
  }) async {
    try {
      final data = await _llamarFuncion('listar_todos', {
        'rrhh_username': rrhhUsername,
        'rrhh_rol': rrhhRol,
        'solo_pendientes': soloPendientes,
      });
      final rows = (data['rows'] as List?) ?? [];
      return rows.map((m) => CambioPuestoModel.fromMap(m as Map<String, dynamic>)).toList();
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
    String procesadoRol = 'rrhh',
    String? observacionRrhh,
    String? reporteHoras,
    String? turnoAnteriorCodCorregido,
    String? turnoNuevoCodCorregido,
  }) async {
    try {
      await _llamarFuncion('procesar', {
        'id': id,
        'rrhh_username': procesadoPor,
        'rrhh_rol': procesadoRol,
        'observacion_rrhh': observacionRrhh,
        'reporte_horas': reporteHoras,
        'turno_anterior_cod_corregido': turnoAnteriorCodCorregido,
        'turno_nuevo_cod_corregido': turnoNuevoCodCorregido,
      });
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
