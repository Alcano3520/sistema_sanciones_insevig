import '../models/cambio_puesto_model.dart';
import '../models/sec_turno_model.dart';
import 'fuzzy_match.dart';

/// Motor de cálculo de horas extra (port de rrhh_reflex/rrhh_insevig/nomina.py).
///
/// ADVERTENCIA SEMÁNTICA (obligatoria, no la quites de ningún lado donde se
/// muestre un resultado): esto es una ESTIMACIÓN con meses de 30 días fijos,
/// NUNCA un cálculo oficial de nómina. No hay fórmula oficial confirmada.
const String sufijoEstimado =
    '(ESTIMADO con meses de 30 días -- no es un calculo oficial de nomina, revisar antes de usarlo)';

const int diasMes = 30;

/// Redondeo banker's (round-half-to-even), igual que `round()` de Python.
/// Dart `num.round()` es half-away-from-zero y NO es equivalente.
int roundBankers(double x) {
  final floor = x.floorToDouble();
  final diff = x - floor;
  final floorInt = floor.toInt();
  if (diff < 0.5) return floorInt;
  if (diff > 0.5) return floorInt + 1;
  return floorInt.isEven ? floorInt : floorInt + 1;
}

class SegmentoHoras {
  final String etiqueta;
  final String? departamento;
  final String turnoNombre;
  final String? codigo;
  final int diaDel;
  final int diaAl;
  final String? fechaDel;
  final String? fechaAl;
  final int dias;
  final double factor;
  final double tC;
  final double tP;
  final int horas25Mes;
  final int horas50Mes;
  final int horas100Mes;
  final int horas25;
  final int horas50;
  final int horas100;

  const SegmentoHoras({
    required this.etiqueta,
    this.departamento,
    required this.turnoNombre,
    this.codigo,
    required this.diaDel,
    required this.diaAl,
    this.fechaDel,
    this.fechaAl,
    required this.dias,
    this.factor = 0,
    this.tC = 0,
    this.tP = 0,
    this.horas25Mes = 0,
    this.horas50Mes = 0,
    this.horas100Mes = 0,
    this.horas25 = 0,
    this.horas50 = 0,
    this.horas100 = 0,
  });

  SegmentoHoras copyWith({
    String? etiqueta,
    String? departamento,
    String? turnoNombre,
    String? codigo,
    int? diaDel,
    int? diaAl,
    String? fechaDel,
    String? fechaAl,
    int? dias,
    double? factor,
    double? tC,
    double? tP,
    int? horas25Mes,
    int? horas50Mes,
    int? horas100Mes,
    int? horas25,
    int? horas50,
    int? horas100,
  }) {
    return SegmentoHoras(
      etiqueta: etiqueta ?? this.etiqueta,
      departamento: departamento ?? this.departamento,
      turnoNombre: turnoNombre ?? this.turnoNombre,
      codigo: codigo ?? this.codigo,
      diaDel: diaDel ?? this.diaDel,
      diaAl: diaAl ?? this.diaAl,
      fechaDel: fechaDel ?? this.fechaDel,
      fechaAl: fechaAl ?? this.fechaAl,
      dias: dias ?? this.dias,
      factor: factor ?? this.factor,
      tC: tC ?? this.tC,
      tP: tP ?? this.tP,
      horas25Mes: horas25Mes ?? this.horas25Mes,
      horas50Mes: horas50Mes ?? this.horas50Mes,
      horas100Mes: horas100Mes ?? this.horas100Mes,
      horas25: horas25 ?? this.horas25,
      horas50: horas50 ?? this.horas50,
      horas100: horas100 ?? this.horas100,
    );
  }
}

class ReporteHoras {
  final bool esEstimado;
  final int diasMes;
  final List<SegmentoHoras> segmentos;
  final int horas25Estimadas;
  final int horas50Estimadas;
  final int horas100Estimadas;
  final List<String> advertencias;

  const ReporteHoras({
    required this.esEstimado,
    this.diasMes = 30,
    required this.segmentos,
    this.horas25Estimadas = 0,
    this.horas50Estimadas = 0,
    this.horas100Estimadas = 0,
    required this.advertencias,
  });
}

/// Horas prorrateadas de un segmento, dado su catálogo de turno y días.
Map<String, int> horasSegmento(SecTurnoModel seccion, int dias) => {
      'horas25': roundBankers((seccion.horasMes25 ?? 0) * dias / diasMes),
      'horas50': roundBankers((seccion.horasMes50 ?? 0) * dias / diasMes),
      'horas100': roundBankers((seccion.horasMes100 ?? 0) * dias / diasMes),
    };

const _placeholdersCod = {'SIN_COD', 'N/A', '-'};

SecTurnoModel? _buscarSeccion(String? codigo, List<SecTurnoModel> catalogo) {
  if (codigo == null || codigo.isEmpty) return null;
  for (final s in catalogo) {
    if (s.codigo == codigo) return s;
  }
  return null;
}

int _ultimoDiaDelMes(int anio, int mes) {
  final primerDiaSiguiente = (mes == 12) ? DateTime(anio + 1, 1, 1) : DateTime(anio, mes + 1, 1);
  return primerDiaSiguiente.subtract(const Duration(days: 1)).day;
}

/// Mapea un día de nómina (1-30) a una fecha calendario real del período
/// ('YYYY-MM'), recortando al último día real del mes (ej. día 30 en febrero
/// -> 28). Devuelve null si el período no parsea.
String? _fechaDeNomina(String periodo, int dia) {
  final partes = periodo.split('-');
  if (partes.length != 2) return null;
  final anio = int.tryParse(partes[0]);
  final mes = int.tryParse(partes[1]);
  if (anio == null || mes == null || mes < 1 || mes > 12) return null;
  final ultimoDia = _ultimoDiaDelMes(anio, mes);
  final diaReal = dia > ultimoDia ? ultimoDia : (dia < 1 ? 1 : dia);
  final fecha = DateTime(anio, mes, diaReal);
  final dd = fecha.day.toString().padLeft(2, '0');
  final mm = fecha.month.toString().padLeft(2, '0');
  return '$dd/$mm/${fecha.year}';
}

class _Acumulador {
  final List<SegmentoHoras> segmentos = [];
  final List<String> advertencias = [];
}

/// Cierra un tramo [diaIni, diaFin) -- medio-abierto, diaFin NO se incluye.
/// Si diaFin <= diaIni se descarta en silencio (dos cambios el mismo día).
void _agregarTramo(
  _Acumulador acc,
  String periodo,
  int diaIni,
  int diaFin,
  String? codigoTurno,
  String? departamento,
  List<SecTurnoModel> catalogo,
) {
  if (diaFin <= diaIni) return;

  final dias = diaFin - diaIni;
  final diaAlMostrado = diaFin - 1;
  final etiqueta = diaIni == diaAlMostrado ? 'Día $diaIni' : 'Días $diaIni al $diaAlMostrado';
  final fechaDel = _fechaDeNomina(periodo, diaIni);
  final fechaAl = _fechaDeNomina(periodo, diaAlMostrado);

  if (codigoTurno == null || codigoTurno.isEmpty) {
    acc.advertencias.add('(baja, ausencia, o turno escrito a mano sin código)');
    acc.segmentos.add(SegmentoHoras(
      etiqueta: etiqueta,
      departamento: departamento,
      turnoNombre: '(sin código de turno)',
      codigo: codigoTurno,
      diaDel: diaIni,
      diaAl: diaAlMostrado,
      fechaDel: fechaDel,
      fechaAl: fechaAl,
      dias: dias,
    ));
    return;
  }

  final seccion = _buscarSeccion(codigoTurno, catalogo);
  if (seccion == null) {
    acc.advertencias.add("Código de turno '$codigoTurno' no encontrado en el catálogo");
    acc.segmentos.add(SegmentoHoras(
      etiqueta: etiqueta,
      departamento: departamento,
      turnoNombre: "(código '$codigoTurno' no encontrado)",
      codigo: codigoTurno,
      diaDel: diaIni,
      diaAl: diaAlMostrado,
      fechaDel: fechaDel,
      fechaAl: fechaAl,
      dias: dias,
    ));
    return;
  }

  final h = horasSegmento(seccion, dias);
  acc.segmentos.add(SegmentoHoras(
    etiqueta: etiqueta,
    departamento: departamento,
    turnoNombre: seccion.nombre,
    codigo: seccion.codigo,
    diaDel: diaIni,
    diaAl: diaAlMostrado,
    fechaDel: fechaDel,
    fechaAl: fechaAl,
    dias: dias,
    factor: seccion.horasMes25 ?? 0,
    tC: seccion.horasMes50 ?? 0,
    tP: seccion.horasMes100 ?? 0,
    horas25Mes: roundBankers(seccion.horasMes25 ?? 0),
    horas50Mes: roundBankers(seccion.horasMes50 ?? 0),
    horas100Mes: roundBankers(seccion.horasMes100 ?? 0),
    horas25: h['horas25']!,
    horas50: h['horas50']!,
    horas100: h['horas100']!,
  ));
}

/// Calcula el reporte de horas (estimado) para un cambio, agrupando todos los
/// cambios del mismo empleado en el mismo período.
///
/// [historialMesAnterior]: opcional, `{Seccion, Nomdep}` del mes anterior
/// (fuente: hoja de nómina real). Hoy no tenemos ese dato disponible desde la
/// app -- el motor funciona correctamente sin él, usando como fallback el
/// turno/departamento "anterior" del primer cambio del mes (comportamiento
/// real del sistema cuando ese lookup no resuelve, no es un apaño).
ReporteHoras calcularReporte({
  required CambioPuestoModel cambio,
  required List<CambioPuestoModel> cambiosDelMismoPeriodo,
  required List<SecTurnoModel> catalogoSecciones,
  Map<String, dynamic>? historialMesAnterior,
}) {
  final acc = _Acumulador();

  final codUpper = cambio.empleadoCod.toUpperCase();
  final codValido = _placeholdersCod.contains(codUpper) ? '' : cambio.empleadoCod;
  if (codValido.isEmpty && (cambio.cedula == null || cambio.cedula!.isEmpty)) {
    acc.advertencias.add(
        'Empleado sin código ni cédula confiables -- el cálculo solo considera este cambio, no el resto del mes.');
  }

  // Cambios del mes: reemplazar la entrada con el mismo id por el `cambio`
  // recibido (puede traer ediciones en pantalla sin guardar), y ordenar por
  // fecha_cambio ascendente.
  final cambiosMes = List<CambioPuestoModel>.from(cambiosDelMismoPeriodo);
  if (cambio.id != null) {
    final idx = cambiosMes.indexWhere((c) => c.id == cambio.id);
    if (idx >= 0) {
      cambiosMes[idx] = cambio;
    } else {
      cambiosMes.add(cambio);
    }
  } else if (cambiosMes.isEmpty) {
    cambiosMes.add(cambio);
  }
  cambiosMes.sort((a, b) => a.fechaCambio.compareTo(b.fechaCambio));

  if (cambiosMes.length > 1) {
    acc.advertencias.add('Este empleado tuvo ${cambiosMes.length} cambios en el mismo período (${cambio.periodo}).');
  }

  if (cambiosMes.isEmpty) {
    return ReporteHoras(esEstimado: false, segmentos: const [], advertencias: acc.advertencias);
  }

  // Punto de partida (día 1).
  String? turnoActual;
  String? departamentoActual;
  final seccionTexto = historialMesAnterior?['Seccion'] as String?;
  if (seccionTexto != null && seccionTexto.isNotEmpty) {
    final codDesdeHistorial = codigoPorNombreSeccion(seccionTexto, catalogoSecciones);
    if (codDesdeHistorial != null) {
      turnoActual = codDesdeHistorial;
      departamentoActual = historialMesAnterior?['Nomdep'] as String?;
    }
  }
  turnoActual ??= cambiosMes.first.turnoAnteriorCod;
  departamentoActual ??= cambiosMes.first.departamentoAnterior;

  var diaCursor = 1;
  for (final c in cambiosMes) {
    final diaCambio = c.fechaCambio.day > diasMes ? diasMes : c.fechaCambio.day;
    if (diaCambio < 1) {
      acc.advertencias.add('Fecha de cambio inválida para un registro del período, se omitió ese corte.');
      continue;
    }

    _agregarTramo(acc, cambio.periodo, diaCursor, diaCambio, turnoActual, departamentoActual, catalogoSecciones);

    diaCursor = diaCambio;
    turnoActual = c.turnoNuevoCod;
    if (c.departamentoNuevo != null && c.departamentoNuevo!.isNotEmpty) {
      departamentoActual = c.departamentoNuevo;
    }
  }
  _agregarTramo(acc, cambio.periodo, diaCursor, diasMes + 1, turnoActual, departamentoActual, catalogoSecciones);

  if (acc.segmentos.isEmpty) {
    acc.advertencias.add('No se generó ningún tramo para este cambio.');
    return ReporteHoras(esEstimado: false, segmentos: const [], advertencias: acc.advertencias);
  }

  var h25 = 0, h50 = 0, h100 = 0;
  for (final s in acc.segmentos) {
    h25 += s.horas25;
    h50 += s.horas50;
    h100 += s.horas100;
  }

  return ReporteHoras(
    esEstimado: true,
    segmentos: acc.segmentos,
    horas25Estimadas: h25,
    horas50Estimadas: h50,
    horas100Estimadas: h100,
    advertencias: acc.advertencias,
  );
}

/// Texto legible del reporte, siempre con el sufijo de "estimado" -- no
/// omitirlo en ningún lugar donde se muestre este resultado a un usuario.
String textoReporte(ReporteHoras r) {
  if (!r.esEstimado || r.segmentos.isEmpty) {
    return 'Sin cálculo de horas disponible.${r.advertencias.isNotEmpty ? ' ${r.advertencias.join(' | ')}' : ''}';
  }
  final buffer = StringBuffer();
  for (final s in r.segmentos) {
    final fechas = (s.fechaDel != null && s.fechaAl != null) ? ' (${s.fechaDel} - ${s.fechaAl})' : '';
    buffer.writeln(
        '${s.etiqueta}$fechas: ${s.departamento ?? '-'} / ${s.turnoNombre} -> 25%: ${s.horas25}h, 50%: ${s.horas50}h, 100%: ${s.horas100}h');
  }
  buffer.writeln('TOTAL: 25%: ${r.horas25Estimadas}h, 50%: ${r.horas50Estimadas}h, 100%: ${r.horas100Estimadas}h');
  if (r.advertencias.isNotEmpty) {
    buffer.writeln('Advertencias: ${r.advertencias.join(' | ')}');
  }
  buffer.write(sufijoEstimado);
  return buffer.toString();
}

// ==========================================
// ✏️ EDICIONES MANUALES (RRHH corrigiendo un cálculo ya hecho)
// ==========================================

/// Recalcula un segmento con nuevos días, reusando el factor/tC/tP ya
/// guardados en el segmento (no vuelve a consultar el catálogo).
SegmentoHoras recalcularSegmentoDias(SegmentoHoras seg, int diasNuevos) {
  return seg.copyWith(
    dias: diasNuevos,
    horas25: roundBankers(seg.factor * diasNuevos / diasMes),
    horas50: roundBankers(seg.tC * diasNuevos / diasMes),
    horas100: roundBankers(seg.tP * diasNuevos / diasMes),
  );
}

/// Recalcula un segmento con un nuevo código de turno. Devuelve null (sin
/// tocar nada) si el código no existe en el catálogo.
SegmentoHoras? recalcularSegmentoTurno(SegmentoHoras seg, String codigoNuevo, List<SecTurnoModel> secciones) {
  final seccion = _buscarSeccion(codigoNuevo, secciones);
  if (seccion == null) return null;
  final h = horasSegmento(seccion, seg.dias);
  return seg.copyWith(
    codigo: seccion.codigo,
    turnoNombre: seccion.nombre,
    factor: seccion.horasMes25 ?? 0,
    tC: seccion.horasMes50 ?? 0,
    tP: seccion.horasMes100 ?? 0,
    horas25Mes: roundBankers(seccion.horasMes25 ?? 0),
    horas50Mes: roundBankers(seccion.horasMes50 ?? 0),
    horas100Mes: roundBankers(seccion.horasMes100 ?? 0),
    horas25: h['horas25'],
    horas50: h['horas50'],
    horas100: h['horas100'],
  );
}

/// Cambia el departamento mostrado de un segmento. Puramente informativo, no
/// afecta ninguna hora.
SegmentoHoras cambiarDepartamentoSegmento(SegmentoHoras seg, String departamentoNuevo) {
  return seg.copyWith(departamento: departamentoNuevo);
}

/// Agrega un tramo a mano (botón "+ Agregar tramo" en la UI de RRHH).
SegmentoHoras? segmentoManual(String codigo, int dias, List<SecTurnoModel> secciones) {
  final seccion = _buscarSeccion(codigo, secciones);
  if (seccion == null) return null;
  final h = horasSegmento(seccion, dias);
  return SegmentoHoras(
    etiqueta: 'Tramo agregado a mano',
    turnoNombre: seccion.nombre,
    codigo: seccion.codigo,
    diaDel: 0,
    diaAl: 0,
    dias: dias,
    factor: seccion.horasMes25 ?? 0,
    tC: seccion.horasMes50 ?? 0,
    tP: seccion.horasMes100 ?? 0,
    horas25Mes: roundBankers(seccion.horasMes25 ?? 0),
    horas50Mes: roundBankers(seccion.horasMes50 ?? 0),
    horas100Mes: roundBankers(seccion.horasMes100 ?? 0),
    horas25: h['horas25']!,
    horas50: h['horas50']!,
    horas100: h['horas100']!,
  );
}

/// Totales de una lista de segmentos (suma de valores ya redondeados).
Map<String, int> totalesSegmentos(List<SegmentoHoras> segmentos) {
  var dias = 0, h25 = 0, h50 = 0, h100 = 0;
  for (final s in segmentos) {
    dias += s.dias;
    h25 += s.horas25;
    h50 += s.horas50;
    h100 += s.horas100;
  }
  return {'dias': dias, 'horas25': h25, 'horas50': h50, 'horas100': h100};
}
