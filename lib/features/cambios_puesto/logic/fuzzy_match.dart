import '../models/sec_turno_model.dart';

/// Fuzzy matching puro Dart, equivalente a rapidfuzz/fuzzywuzzy (Python),
/// usado por `nomina_engine.dart` para sugerir correcciones de datos escritos
/// a mano por coordinadores (nombre de empleado, departamento, turno).
///
/// Los umbrales de las funciones `sugerir*` están calibrados contra datos
/// reales de producción (ver rrhh_reflex/rrhh_insevig/nomina.py) -- no
/// cambiarlos sin volver a validar contra casos reales.

/// Catálogo mínimo de empleado para `sugerirEmpleado`.
class EmpleadoCatalogo {
  final String nombre;
  final String cedula;
  final String departamento;
  const EmpleadoCatalogo({required this.nombre, required this.cedula, required this.departamento});
}

// ==========================================
// 🔤 NORMALIZADORES
// ==========================================

/// Quita "$1,234.56" tipo sueldo pegado al texto, colapsa espacios, quita
/// guiones/espacios en los bordes y pasa a mayúsculas.
/// OJO: a diferencia de _quitar_sueldo (Flask), esta versión SÍ hace upper()
/// -- es la usada internamente por el motor de cálculo, no por la UI del
/// coordinador.
String sinSueldo(String texto) {
  final sinMonto = texto.replaceAll(RegExp(r'\$[\d.,]+'), '');
  final colapsado = sinMonto.replaceAll(RegExp(r'\s+'), ' ').trim();
  final sinGuiones = colapsado.replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '').trim();
  return sinGuiones.toUpperCase();
}

final RegExp _soloDigitos = RegExp(r'^\d+$');

/// Rellena con ceros a la izquierda hasta 3 dígitos si es un código numérico
/// puro (ej. "9" -> "009"); si no es todo dígitos, solo recorta espacios.
String normalizarCodigo(String c) {
  final t = c.trim();
  if (_soloDigitos.hasMatch(t)) return t.padLeft(3, '0');
  return t;
}

/// Rellena con ceros a la izquierda hasta 10 dígitos (cédula ecuatoriana) si
/// es un número puro más corto; si no, solo recorta espacios.
String normalizarCedula(String c) {
  final t = c.trim();
  if (_soloDigitos.hasMatch(t) && t.length < 10) return t.padLeft(10, '0');
  return t;
}

/// Set de secuencias de dígitos presentes en el texto (como strings, "05" !=
/// "5" -- comparación de conjuntos completos, no de valores numéricos).
Set<String> numeros(String? texto) {
  if (texto == null) return {};
  return RegExp(r'\d+').allMatches(texto).map((m) => m.group(0)!).toSet();
}

List<String> _tokens(String s) => s.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

// ==========================================
// 🧮 SCORERS (equivalentes rapidfuzz)
// ==========================================

/// Longitud de la subsecuencia común más larga (LCS), DP O(n*m).
int _lcsLength(String a, String b) {
  final n = a.length, m = b.length;
  if (n == 0 || m == 0) return 0;
  var prev = List<int>.filled(m + 1, 0);
  for (var i = 1; i <= n; i++) {
    final curr = List<int>.filled(m + 1, 0);
    for (var j = 1; j <= m; j++) {
      if (a[i - 1] == b[j - 1]) {
        curr[j] = prev[j - 1] + 1;
      } else {
        curr[j] = curr[j - 1] > prev[j] ? curr[j - 1] : prev[j];
      }
    }
    prev = curr;
  }
  return prev[m];
}

/// Ratio basado en distancia Indel vía LCS: `2*lcs / (len(a)+len(b)) * 100`.
/// Ambas cadenas vacías -> 100 (idénticas, caso trivial).
int ratio(String a, String b) {
  final total = a.length + b.length;
  if (total == 0) return 100;
  final lcs = _lcsLength(a, b);
  return ((2 * lcs) / total * 100).round();
}

/// Tokeniza por espacios, ordena alfabéticamente, reúne, y aplica [ratio].
int tokenSortRatio(String a, String b) {
  final ta = _tokens(a)..sort();
  final tb = _tokens(b)..sort();
  return ratio(ta.join(' '), tb.join(' '));
}

/// Algoritmo exacto de fuzzywuzzy/rapidfuzz `token_set_ratio`.
int tokenSetRatio(String a, String b) {
  final t1 = _tokens(a).toSet();
  final t2 = _tokens(b).toSet();

  final interseccion = t1.intersection(t2).toList()..sort();
  final diff1 = t1.difference(t2).toList()..sort();
  final diff2 = t2.difference(t1).toList()..sort();

  final sortedSect = interseccion.join(' ');
  final sorted1 = [sortedSect, diff1.join(' ')].where((s) => s.isNotEmpty).join(' ').trim();
  final sorted2 = [sortedSect, diff2.join(' ')].where((s) => s.isNotEmpty).join(' ').trim();

  final r1 = ratio(sortedSect, sorted1);
  final r2 = ratio(sortedSect, sorted2);
  final r3 = ratio(sorted1, sorted2);
  return [r1, r2, r3].reduce((x, y) => x > y ? x : y);
}

/// Caracteres ordenados alfabéticamente sin espacios -- para comparar por
/// "anagrama" (ej. "6D9HN" vs "9HN6D" son el mismo patrón reordenado).
String charsOrdenados(String t) {
  final sinEspacios = t.replaceAll(' ', '');
  final chars = sinEspacios.split('')..sort();
  return chars.join();
}

// ==========================================
// 💡 SUGERENCIAS (umbrales calibrados, no cambiar)
// ==========================================

/// Sugiere empleados por nombre escrito a mano. Umbral >= 85 (alto a
/// propósito: con nombres completos, un score bajo suele ser OTRA persona
/// con un apellido en común, no un typo -- sugerir eso arriesgaría pegarle
/// la cédula de otro empleado). Vacío si ya hay match exacto.
List<Map<String, dynamic>> sugerirEmpleado(
  String nombreEscrito,
  List<EmpleadoCatalogo> empleados, {
  int topN = 3,
}) {
  final escrito = nombreEscrito.trim().toUpperCase();
  if (empleados.any((e) => e.nombre.trim().toUpperCase() == escrito)) return [];

  final candidatos = <Map<String, dynamic>>[];
  for (final e in empleados) {
    final score = tokenSortRatio(escrito, e.nombre.trim().toUpperCase());
    if (score >= 85) {
      candidatos.add({
        'nombre': e.nombre,
        'cedula': e.cedula,
        'departamento': e.departamento,
        'score': score,
      });
    }
  }
  candidatos.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
  return candidatos.take(topN).toList();
}

/// Sugiere departamentos conocidos. Umbral >= 85. Regla de números: si AMBOS
/// lados tienen números y son distintos, el candidato se descarta ANTES de
/// puntuar (hard filter) -- así "GAMMA 35" nunca sugiere "GAMMA 13".
List<Map<String, dynamic>> sugerirDepartamento(
  String deptoEscrito,
  List<String> departamentosConocidos, {
  int topN = 3,
}) {
  final deptoNorm = sinSueldo(deptoEscrito);
  final numerosEscrito = numeros(deptoNorm);

  final candidatos = <Map<String, dynamic>>[];
  for (final d in departamentosConocidos) {
    final dNorm = sinSueldo(d);
    final numerosD = numeros(dNorm);
    if (numerosEscrito.isNotEmpty && numerosD.isNotEmpty && !_setEquals(numerosEscrito, numerosD)) {
      continue;
    }
    final score = tokenSetRatio(deptoNorm, dNorm);
    if (score >= 85) {
      candidatos.add({'departamento': d, 'score': score});
    }
  }
  candidatos.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
  return candidatos.take(topN).toList();
}

bool _setEquals(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

/// Sugiere secciones/turnos por texto libre. Umbral >= 60. Doble score (toma
/// el máximo): comparación por palabras con el departamento como contexto
/// concatenado, y comparación por "anagrama" de caracteres (sin el
/// departamento) para detectar patrones de turno reordenados
/// (ej. "6D9HN" vs "9HN6D").
List<Map<String, dynamic>> sugerirSecciones(
  String textoLibre,
  List<SecTurnoModel> secciones, {
  int topN = 5,
  String departamento = '',
}) {
  final textoLimpio = sinSueldo(textoLibre);
  final textoConDepto = sinSueldo('$departamento $textoLibre');
  final charsTexto = charsOrdenados(textoLimpio);

  final candidatos = <Map<String, dynamic>>[];
  for (final s in secciones) {
    final nombreLimpio = sinSueldo(s.nombre);
    final scorePalabras = tokenSetRatio(textoConDepto, nombreLimpio);
    final scoreChars = ratio(charsTexto, charsOrdenados(nombreLimpio));
    final score = scorePalabras > scoreChars ? scorePalabras : scoreChars;
    if (score >= 60) {
      candidatos.add({'codigo': s.codigo, 'nombre': s.nombre, 'score': score});
    }
  }
  candidatos.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
  return candidatos.take(topN).toList();
}

/// Resuelve un texto de sección (tal como viene en el histórico de nómina) a
/// un código de `sec_turnos`. Primero intenta match exacto (sinSueldo);
/// si no hay, usa el score más alto de tokenSetRatio, umbral >= 90 (más alto
/// que sugerirSecciones porque esto alimenta un cálculo, no solo una
/// sugerencia visual).
String? codigoPorNombreSeccion(String textoSeccion, List<SecTurnoModel> secciones) {
  final textoNorm = sinSueldo(textoSeccion);
  for (final s in secciones) {
    if (sinSueldo(s.nombre) == textoNorm) return s.codigo;
  }

  String? mejorCodigo;
  var mejorScore = -1;
  for (final s in secciones) {
    final score = tokenSetRatio(textoNorm, sinSueldo(s.nombre));
    if (score > mejorScore) {
      mejorScore = score;
      mejorCodigo = s.codigo;
    }
  }
  if (mejorScore >= 90) return mejorCodigo;
  return null;
}
