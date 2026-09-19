/// Modelo de "Cambio de Puesto" / novedad de coordinador (tabla `cambios_puesto`,
/// proyecto sistema-sanciones-insevig). Origen: migración desde Google Sheets
/// "CAMBIOS_TODOS" (apps Flask/Reflex legadas) — ver HANDOFF_UNIFICACION_FLUTTER.md.
///
/// Nombres de columna renombrados respecto al Sheet original para evitar el cruce
/// confuso heredado (PUESTO_*_COD era en realidad el turno, PUESTO_*_NOM el
/// departamento): turno_*_cod / departamento_* / turno_*_texto.
class CambioPuestoModel {
  final int? id;
  final String? supervisorId;
  final String? supervisorNombre;
  final String empleadoCod;
  final String? empleadoNombre;
  final String? cedula;
  final String periodo;
  final DateTime fechaCambio;
  final String? turnoAnteriorCod;
  final String? departamentoAnterior;
  final String? turnoAnteriorTexto;
  final String? turnoNuevoCod;
  final String? departamentoNuevo;
  final String? turnoNuevoTexto;
  final String motivo;
  final String? observaciones;
  final bool procesado;
  final String? observacionRrhh;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? procesadoPor;
  final String? reporteHoras;
  final DateTime? fechaHasta;
  final String? cobertura;

  const CambioPuestoModel({
    this.id,
    this.supervisorId,
    this.supervisorNombre,
    required this.empleadoCod,
    this.empleadoNombre,
    this.cedula,
    required this.periodo,
    required this.fechaCambio,
    this.turnoAnteriorCod,
    this.departamentoAnterior,
    this.turnoAnteriorTexto,
    this.turnoNuevoCod,
    this.departamentoNuevo,
    this.turnoNuevoTexto,
    required this.motivo,
    this.observaciones,
    this.procesado = false,
    this.observacionRrhh,
    this.createdAt,
    this.updatedAt,
    this.procesadoPor,
    this.reporteHoras,
    this.fechaHasta,
    this.cobertura,
  });

  /// Motivos que representan un cambio real de turno/departamento -> disparan
  /// el cálculo de horas.
  static const motivosCambio = [
    'ROTACION DE RUTAS',
    'ROTACION DE PERSONAL',
    'CAMBIO DE AREA',
    'OTRA',
    'CAMBIO DE HORARIO',
  ];

  /// Motivos de ausencia/salida -- NO disparan cálculo de horas.
  static const motivosNoCambio = [
    'VACACIONES',
    'RENUNCIA',
    'VOLANTE',
    'PERMISO',
    'LICENCIA',
    'SUSPENSION',
    'PERMISO MEDICO',
    'FALLECIMIENTO',
    'PATERNIDAD/MATERNIDAD',
    'LEVANTAMIENTO DE SUSPENSION',
  ];

  static const opcionesMotivo = [...motivosCambio, ...motivosNoCambio];

  /// Colores hex por motivo (idénticos a las apps Flask/Reflex legadas).
  static const Map<String, int> _motivoColorHex = {
    'VACACIONES': 0xFF0EA5E9,
    'RENUNCIA': 0xFF6B7280,
    'VOLANTE': 0xFFD97706,
    'PERMISO': 0xFFD97706,
    'LICENCIA': 0xFFD97706,
    'SUSPENSION': 0xFFDC2626,
    'PERMISO MEDICO': 0xFF9333EA,
    'FALLECIMIENTO': 0xFF374151,
    'PATERNIDAD/MATERNIDAD': 0xFFDB2777,
    'LEVANTAMIENTO DE SUSPENSION': 0xFF16A34A,
  };

  /// Color por defecto para motivos de tipo "cambio real".
  static const int colorMotivoCambioHex = 0xFF1A5C9E;

  int get colorMotivoHex => colorHexParaMotivo(motivo);

  /// Color hex para un motivo sin necesitar una instancia completa del modelo.
  static int colorHexParaMotivo(String motivo) => _motivoColorHex[motivo] ?? colorMotivoCambioHex;

  bool get esMotivoCambio => motivosCambio.contains(motivo);
  bool get requiereCalculoHoras => esMotivoCambio;

  /// Parsea una fila de `Cambios_nov_cambios` (proyecto empleados-insevig,
  /// nombres de columna ORIGINALES del sistema legado -- puesto_*_cod/nom,
  /// turno_anterior/turno_nuevo -- no los renombrados que usamos en el
  /// snapshot histórico `cambios_puesto`).
  factory CambioPuestoModel.fromMap(Map<String, dynamic> map) {
    return CambioPuestoModel(
      id: map['id'] as int?,
      supervisorId: map['supervisor_id'] as String?,
      supervisorNombre: map['supervisor_nombre'] as String?,
      empleadoCod: map['empleado_cod'] as String? ?? '',
      empleadoNombre: map['empleado_nombre'] as String?,
      cedula: map['cedula'] as String?,
      periodo: map['periodo'] as String? ?? '',
      fechaCambio: map['fecha_cambio'] != null
          ? DateTime.parse(map['fecha_cambio'] as String)
          : DateTime.now(),
      turnoAnteriorCod: map['puesto_anterior_cod'] as String?,
      departamentoAnterior: map['puesto_anterior_nom'] as String?,
      turnoAnteriorTexto: map['turno_anterior'] as String?,
      turnoNuevoCod: map['puesto_nuevo_cod'] as String?,
      departamentoNuevo: map['puesto_nuevo_nom'] as String?,
      turnoNuevoTexto: map['turno_nuevo'] as String?,
      motivo: map['motivo'] as String? ?? '',
      observaciones: map['observaciones'] as String?,
      procesado: map['procesado'] as bool? ?? false,
      observacionRrhh: map['observacion_rrhh'] as String?,
      createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'] as String) : null,
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'] as String) : null,
      procesadoPor: map['procesado_por'] as String?,
      reporteHoras: map['reporte_horas'] as String?,
      fechaHasta: map['fecha_hasta'] != null ? DateTime.tryParse(map['fecha_hasta'] as String) : null,
      cobertura: map['cobertura'] as String?,
    );
  }

  /// Para INSERT/UPDATE. No incluye `id` (lo asigna la secuencia) ni
  /// `created_at`/`updated_at` (los maneja la base de datos por default/trigger).
  Map<String, dynamic> toInsertMap() {
    return {
      if (supervisorId != null) 'supervisor_id': supervisorId,
      'supervisor_nombre': supervisorNombre,
      'empleado_cod': empleadoCod,
      'empleado_nombre': empleadoNombre,
      'cedula': cedula,
      'periodo': periodo,
      'fecha_cambio': fechaCambio.toIso8601String().split('T')[0],
      'turno_anterior_cod': turnoAnteriorCod,
      'departamento_anterior': departamentoAnterior,
      'turno_anterior_texto': turnoAnteriorTexto,
      'turno_nuevo_cod': turnoNuevoCod,
      'departamento_nuevo': departamentoNuevo,
      'turno_nuevo_texto': turnoNuevoTexto,
      'motivo': motivo,
      'observaciones': observaciones,
      'procesado': procesado,
      'observacion_rrhh': observacionRrhh,
      'procesado_por': procesadoPor,
      'reporte_horas': reporteHoras,
      'fecha_hasta': fechaHasta?.toIso8601String().split('T')[0],
      'cobertura': cobertura,
    };
  }

  CambioPuestoModel copyWith({
    int? id,
    String? supervisorId,
    String? supervisorNombre,
    String? empleadoCod,
    String? empleadoNombre,
    String? cedula,
    String? periodo,
    DateTime? fechaCambio,
    String? turnoAnteriorCod,
    String? departamentoAnterior,
    String? turnoAnteriorTexto,
    String? turnoNuevoCod,
    String? departamentoNuevo,
    String? turnoNuevoTexto,
    String? motivo,
    String? observaciones,
    bool? procesado,
    String? observacionRrhh,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? procesadoPor,
    String? reporteHoras,
    DateTime? fechaHasta,
    String? cobertura,
  }) {
    return CambioPuestoModel(
      id: id ?? this.id,
      supervisorId: supervisorId ?? this.supervisorId,
      supervisorNombre: supervisorNombre ?? this.supervisorNombre,
      empleadoCod: empleadoCod ?? this.empleadoCod,
      empleadoNombre: empleadoNombre ?? this.empleadoNombre,
      cedula: cedula ?? this.cedula,
      periodo: periodo ?? this.periodo,
      fechaCambio: fechaCambio ?? this.fechaCambio,
      turnoAnteriorCod: turnoAnteriorCod ?? this.turnoAnteriorCod,
      departamentoAnterior: departamentoAnterior ?? this.departamentoAnterior,
      turnoAnteriorTexto: turnoAnteriorTexto ?? this.turnoAnteriorTexto,
      turnoNuevoCod: turnoNuevoCod ?? this.turnoNuevoCod,
      departamentoNuevo: departamentoNuevo ?? this.departamentoNuevo,
      turnoNuevoTexto: turnoNuevoTexto ?? this.turnoNuevoTexto,
      motivo: motivo ?? this.motivo,
      observaciones: observaciones ?? this.observaciones,
      procesado: procesado ?? this.procesado,
      observacionRrhh: observacionRrhh ?? this.observacionRrhh,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      procesadoPor: procesadoPor ?? this.procesadoPor,
      reporteHoras: reporteHoras ?? this.reporteHoras,
      fechaHasta: fechaHasta ?? this.fechaHasta,
      cobertura: cobertura ?? this.cobertura,
    );
  }
}
