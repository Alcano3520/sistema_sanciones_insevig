/// Permisos de un coordinador sobre el módulo Cambios de Puesto
/// (tabla `coordinador_permisos`, proyecto sistema-sanciones-insevig).
///
/// El rol en `profiles` sigue siendo `supervisor` (convención ya usada por el
/// sistema legado) — que alguien sea "coordinador" de este módulo se define por
/// tener (o no) una fila aquí, no por `profiles.role`.
class CoordinadorPermisoModel {
  final int id;
  final String profileId;
  final String supervisorNombreLegado;

  /// Códigos de `sec_turnos.codigo` que este coordinador puede usar como
  /// "turno nuevo" al crear un cambio. Lista vacía = sin restricción (puede
  /// usar cualquier turno).
  final List<String> turnosPermitidos;

  final bool activo;

  const CoordinadorPermisoModel({
    required this.id,
    required this.profileId,
    required this.supervisorNombreLegado,
    required this.turnosPermitidos,
    this.activo = true,
  });

  bool get sinRestriccion => turnosPermitidos.isEmpty;

  bool puedeUsarTurno(String codigoTurno) {
    if (sinRestriccion) return true;
    return turnosPermitidos.contains(codigoTurno);
  }

  factory CoordinadorPermisoModel.fromMap(Map<String, dynamic> map) {
    return CoordinadorPermisoModel(
      id: map['id'] as int,
      profileId: map['profile_id'] as String,
      supervisorNombreLegado: map['supervisor_nombre_legado'] as String? ?? '',
      turnosPermitidos: (map['turnos_permitidos'] as List?)?.map((e) => e.toString()).toList() ?? [],
      activo: map['activo'] as bool? ?? true,
    );
  }
}
