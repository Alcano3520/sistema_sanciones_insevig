import 'package:flutter/material.dart';
import '../models/cambio_puesto_model.dart';
import '../models/sec_turno_model.dart';
import '../services/cambio_puesto_service.dart';
import '../logic/nomina_engine.dart';
import '../logic/fuzzy_match.dart' show sugerirSecciones;

/// RRHH procesa un cambio individual: si es un cambio real de puesto/turno,
/// calcula (estimado) las horas 25/50/100%; si es una novedad simple, solo
/// registra la observación.
class ProcesarCambioScreen extends StatefulWidget {
  final CambioPuestoModel cambio;
  final String procesadoPor;
  final String procesadoRol;

  const ProcesarCambioScreen({
    super.key,
    required this.cambio,
    required this.procesadoPor,
    this.procesadoRol = 'rrhh',
  });

  @override
  State<ProcesarCambioScreen> createState() => _ProcesarCambioScreenState();
}

class _ProcesarCambioScreenState extends State<ProcesarCambioScreen> {
  final _service = CambioPuestoService();
  final _observacionCtrl = TextEditingController();

  bool _cargando = true;
  bool _guardando = false;
  List<SecTurnoModel> _catalogo = [];
  ReporteHoras? _reporte;
  List<SegmentoHoras> _segmentosEditables = [];

  String? _turnoAnteriorCodCorregido;
  String? _turnoNuevoCodCorregido;
  List<Map<String, dynamic>> _sugerenciasAnterior = [];
  List<Map<String, dynamic>> _sugerenciasNuevo = [];

  @override
  void initState() {
    super.initState();
    if (widget.cambio.esMotivoCambio) {
      _cargarYCalcular();
    } else {
      _cargando = false;
    }
  }

  @override
  void dispose() {
    _observacionCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarYCalcular() async {
    setState(() => _cargando = true);
    try {
      final catalogo = await _service.getTurnosConSueldo();
      final delPeriodo = await _service.getCambiosDelPeriodo(
        periodo: widget.cambio.periodo,
        empleadoCod: widget.cambio.empleadoCod,
        cedula: widget.cambio.cedula,
        rrhhUsername: widget.procesadoPor,
        rrhhRol: widget.procesadoRol,
      );

      if (!mounted) return;
      setState(() {
        _catalogo = catalogo;
        _sugerenciasAnterior = (widget.cambio.turnoAnteriorCod == null ||
                !catalogo.any((t) => t.codigo == widget.cambio.turnoAnteriorCod))
            ? sugerirSecciones(
                widget.cambio.turnoAnteriorTexto ?? widget.cambio.departamentoAnterior ?? '',
                catalogo,
                departamento: widget.cambio.departamentoAnterior ?? '',
              )
            : [];
        _sugerenciasNuevo = (widget.cambio.turnoNuevoCod == null ||
                !catalogo.any((t) => t.codigo == widget.cambio.turnoNuevoCod))
            ? sugerirSecciones(
                widget.cambio.turnoNuevoTexto ?? widget.cambio.departamentoNuevo ?? '',
                catalogo,
                departamento: widget.cambio.departamentoNuevo ?? '',
              )
            : [];
      });

      _recalcular(delPeriodo);
    } catch (e) {
      print('❌ Error calculando horas para cambio ${widget.cambio.id}: $e');
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  void _recalcular(List<CambioPuestoModel> delPeriodo) {
    final cambioCorregido = widget.cambio.copyWith(
      turnoAnteriorCod: _turnoAnteriorCodCorregido ?? widget.cambio.turnoAnteriorCod,
      turnoNuevoCod: _turnoNuevoCodCorregido ?? widget.cambio.turnoNuevoCod,
    );
    final reporte = calcularReporte(
      cambio: cambioCorregido,
      cambiosDelMismoPeriodo: delPeriodo,
      catalogoSecciones: _catalogo,
    );
    if (!mounted) return;
    setState(() {
      _reporte = reporte;
      _segmentosEditables = List.of(reporte.segmentos);
      _cargando = false;
    });
  }

  Future<void> _aplicarCorreccionYRecalcular({String? anteriorCod, String? nuevoCod}) async {
    setState(() {
      if (anteriorCod != null) _turnoAnteriorCodCorregido = anteriorCod;
      if (nuevoCod != null) _turnoNuevoCodCorregido = nuevoCod;
    });
    final delPeriodo = await _service.getCambiosDelPeriodo(
      periodo: widget.cambio.periodo,
      empleadoCod: widget.cambio.empleadoCod,
      cedula: widget.cambio.cedula,
      rrhhUsername: widget.procesadoPor,
      rrhhRol: widget.procesadoRol,
    );
    _recalcular(delPeriodo);
  }

  void _editarDiasSegmento(int index, int diasNuevos) {
    if (diasNuevos <= 0) return;
    setState(() {
      _segmentosEditables[index] = recalcularSegmentoDias(_segmentosEditables[index], diasNuevos);
    });
  }

  void _cambiarTurnoSegmento(int index, String codigoNuevo) {
    final recalculado = recalcularSegmentoTurno(_segmentosEditables[index], codigoNuevo, _catalogo);
    if (recalculado == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ese código de turno no existe en el catálogo'), backgroundColor: Colors.red),
      );
      return;
    }
    setState(() => _segmentosEditables[index] = recalculado);
  }

  void _agregarTramoManual() {
    if (_catalogo.isEmpty) return;
    final nuevo = segmentoManual(_catalogo.first.codigo, 1, _catalogo);
    if (nuevo != null) setState(() => _segmentosEditables.add(nuevo));
  }

  String get _reporteTextoActual {
    if (_reporte == null) return '';
    final reporteConEdiciones = ReporteHoras(
      esEstimado: _reporte!.esEstimado,
      segmentos: _segmentosEditables,
      advertencias: _reporte!.advertencias,
      horas25Estimadas: totalesSegmentos(_segmentosEditables)['horas25']!,
      horas50Estimadas: totalesSegmentos(_segmentosEditables)['horas50']!,
      horas100Estimadas: totalesSegmentos(_segmentosEditables)['horas100']!,
    );
    return textoReporte(reporteConEdiciones);
  }

  Future<void> _confirmarProcesamiento() async {
    setState(() => _guardando = true);
    final ok = await _service.procesarCambio(
      widget.cambio.id!,
      procesadoPor: widget.procesadoPor,
      observacionRrhh: _observacionCtrl.text.trim().isEmpty ? null : _observacionCtrl.text.trim(),
      reporteHoras: widget.cambio.esMotivoCambio ? _reporteTextoActual : null,
      turnoAnteriorCodCorregido: _turnoAnteriorCodCorregido,
      turnoNuevoCodCorregido: _turnoNuevoCodCorregido,
    );
    if (!mounted) return;
    setState(() => _guardando = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ Cambio procesado'), backgroundColor: Colors.green),
      );
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo procesar. Intenta de nuevo.'), backgroundColor: Colors.red),
      );
    }
  }

  void _exportarCsv() {
    final buffer = StringBuffer();
    buffer.writeln('Fecha,Empleado,Departamento,Turno,Dias,Horas 25%,Horas 50%,Horas 100%');
    for (final s in _segmentosEditables) {
      final fecha = (s.fechaDel != null && s.fechaAl != null) ? '${s.fechaDel} - ${s.fechaAl}' : s.etiqueta;
      buffer.writeln(
        '"$fecha","${widget.cambio.empleadoNombre ?? widget.cambio.empleadoCod}","${s.departamento ?? ''}",'
        '"${s.turnoNombre}",${s.dias},${s.horas25},${s.horas50},${s.horas100}',
      );
    }
    final t = totalesSegmentos(_segmentosEditables);
    buffer.writeln('"TOTAL","","","",${t['dias']},${t['horas25']},${t['horas50']},${t['horas100']}');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('CSV — copiar y pegar en Excel'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(buffer.toString(), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cambio;
    return Scaffold(
      appBar: AppBar(
        title: Text(c.empleadoNombre?.isNotEmpty == true ? c.empleadoNombre! : c.empleadoCod),
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        actions: [
          if (c.esMotivoCambio && _segmentosEditables.isNotEmpty)
            IconButton(icon: const Icon(Icons.download), tooltip: 'Exportar CSV', onPressed: _exportarCsv),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _datosGenerales(c),
                const SizedBox(height: 20),
                if (c.esMotivoCambio) ..._seccionCalculoHoras() else _seccionNovedad(c),
                const SizedBox(height: 20),
                const Text('Observación RRHH', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _observacionCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: _guardando ? null : _confirmarProcesamiento,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: const Color(0xFF1E3A8A),
                  ),
                  child: _guardando
                      ? const SizedBox(
                          height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Confirmar procesamiento', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
    );
  }

  Widget _datosGenerales(CambioPuestoModel c) {
    final colorMotivo = Color(c.colorMotivoHex);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: colorMotivo, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(c.motivo, style: TextStyle(color: colorMotivo, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _fila('Empleado', c.empleadoNombre ?? '-'),
            _fila('Código', c.empleadoCod),
            if (c.cedula != null) _fila('Cédula', c.cedula!),
            _fila('Fecha', '${c.fechaCambio.day}/${c.fechaCambio.month}/${c.fechaCambio.year} (${c.periodo})'),
            _fila('Coordinador', c.supervisorNombre ?? '-'),
            if (c.departamentoAnterior != null) _fila('Departamento anterior', c.departamentoAnterior!),
            if (c.turnoAnteriorTexto != null) _fila('Turno anterior', c.turnoAnteriorTexto!),
            if (c.departamentoNuevo != null) _fila('Departamento nuevo', c.departamentoNuevo!),
            if (c.turnoNuevoTexto != null) _fila('Turno nuevo', c.turnoNuevoTexto!),
            if (c.fechaHasta != null)
              _fila('Fecha hasta', '${c.fechaHasta!.day}/${c.fechaHasta!.month}/${c.fechaHasta!.year}'),
            if (c.cobertura != null) _fila('Cobertura', c.cobertura!),
            if (c.observaciones != null && c.observaciones!.isNotEmpty) _fila('Observaciones', c.observaciones!),
          ],
        ),
      ),
    );
  }

  Widget _fila(String label, String valor) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 13, color: Colors.black87),
            children: [
              TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: valor),
            ],
          ),
        ),
      );

  Widget _seccionNovedad(CambioPuestoModel c) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'Esta novedad no dispara cálculo de horas. Solo revisa los datos de arriba y confirma el procesamiento.',
          style: TextStyle(color: Colors.black54),
        ),
      ),
    );
  }

  List<Widget> _seccionCalculoHoras() {
    if (_sugerenciasAnterior.isNotEmpty || _sugerenciasNuevo.isNotEmpty) {
      return [_tarjetaSugerencias()];
    }
    if (_reporte == null || _segmentosEditables.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text('No se pudo generar el cálculo de horas para este cambio.'),
          ),
        ),
      ];
    }

    final totales = totalesSegmentos(_segmentosEditables);

    return [
      const Text('Cálculo de horas (estimado)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(height: 8),
      ..._segmentosEditables.asMap().entries.map((e) => _tarjetaSegmento(e.key, e.value)),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _agregarTramoManual,
        icon: const Icon(Icons.add),
        label: const Text('Agregar tramo a mano'),
      ),
      const SizedBox(height: 12),
      Card(
        color: const Color(0xFFEFF3FA),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'TOTAL — Días: ${totales['dias']} · 25%: ${totales['horas25']}h · 50%: ${totales['horas50']}h · 100%: ${totales['horas100']}h',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.amber[50], borderRadius: BorderRadius.circular(6)),
        child: Text(sufijoEstimado, style: TextStyle(fontSize: 11, color: Colors.amber[900])),
      ),
    ];
  }

  Widget _tarjetaSugerencias() {
    return Card(
      color: Colors.amber[50],
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('El turno anterior o nuevo no coincide con ningún código del catálogo. Elige la sugerencia correcta antes de calcular:',
                style: TextStyle(fontWeight: FontWeight.bold)),
            if (_sugerenciasAnterior.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Turno anterior:'),
              Wrap(
                spacing: 6,
                children: _sugerenciasAnterior
                    .map((s) => ActionChip(
                          label: Text('${s['nombre']} (${s['score']}%)'),
                          onPressed: () => _aplicarCorreccionYRecalcular(anteriorCod: s['codigo'] as String),
                        ))
                    .toList(),
              ),
            ],
            if (_sugerenciasNuevo.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Turno nuevo:'),
              Wrap(
                spacing: 6,
                children: _sugerenciasNuevo
                    .map((s) => ActionChip(
                          label: Text('${s['nombre']} (${s['score']}%)'),
                          onPressed: () => _aplicarCorreccionYRecalcular(nuevoCod: s['codigo'] as String),
                        ))
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tarjetaSegmento(int index, SegmentoHoras s) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.etiqueta, style: const TextStyle(fontWeight: FontWeight.bold)),
            if (s.departamento != null) Text(s.departamento!, style: const TextStyle(fontSize: 12)),
            Text(s.turnoNombre, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: s.dias.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Días', isDense: true, border: OutlineInputBorder()),
                    onFieldSubmitted: (v) {
                      final n = int.tryParse(v);
                      if (n != null) _editarDiasSegmento(index, n);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _catalogo.any((t) => t.codigo == s.codigo) ? s.codigo : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Turno', isDense: true, border: OutlineInputBorder()),
                    items: _catalogo
                        .map((t) => DropdownMenuItem(value: t.codigo, child: Text(t.nombre, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _cambiarTurnoSegmento(index, v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('25%: ${s.horas25}h · 50%: ${s.horas50}h · 100%: ${s.horas100}h',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
