/// Catálogo de turnos/sección (tabla `sec_turnos`, proyecto sistema-sanciones-insevig).
/// Sembrado desde `dbtablas` (tipo='SEC', codemp='10') del proyecto empleados-insevig.
class SecTurnoModel {
  final int id;
  final String codigo;
  final String nombre;

  /// Horas TOTALES del mes a recargo 25% para este turno (NO es un porcentaje).
  final double? horasMes25;

  /// Horas TOTALES del mes a recargo 50%.
  final double? horasMes50;

  /// Horas TOTALES del mes a recargo 100%.
  final double? horasMes100;

  final bool activo;

  const SecTurnoModel({
    required this.id,
    required this.codigo,
    required this.nombre,
    this.horasMes25,
    this.horasMes50,
    this.horasMes100,
    this.activo = true,
  });

  factory SecTurnoModel.fromMap(Map<String, dynamic> map) {
    return SecTurnoModel(
      id: map['id'] as int,
      codigo: map['codigo'] as String,
      nombre: map['nombre'] as String,
      horasMes25: (map['horas_mes_25'] as num?)?.toDouble(),
      horasMes50: (map['horas_mes_50'] as num?)?.toDouble(),
      horasMes100: (map['horas_mes_100'] as num?)?.toDouble(),
      activo: map['activo'] as bool? ?? true,
    );
  }

  /// Nombre del turno sin el sueldo pegado (ej. "12H6D $901 INC-FR ADEPASA (2026)" -> "12H6D INC-FR ADEPASA (2026)").
  /// El coordinador nunca debe ver el sueldo real de un turno.
  String get nombreSinSueldo {
    return nombre
        .replaceAll(RegExp(r'\$[\d.,]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^-+|-+$'), '')
        .trim();
  }
}
