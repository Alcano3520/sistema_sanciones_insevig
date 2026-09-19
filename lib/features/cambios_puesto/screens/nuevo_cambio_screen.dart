import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/cambio_puesto_model.dart';
import '../models/coordinador_permiso_model.dart';
import '../services/cambio_puesto_service.dart';
import '../services/catalogo_empleados_service.dart';

/// Formulario para que un coordinador registre (o edite) un cambio de
/// puesto/turno o una novedad (vacaciones, permiso, etc.).
///
/// Port fiel de `web_cambios_puesto/templates/coordinador.html` (formulario
/// modal + JS) y `app.py` (`departamento_seccion_map`, `buscar_empleados`,
/// `_validar_permiso_seccion`, `agregar_cambio`, `editar_cambio`).
class NuevoCambioScreen extends StatefulWidget {
  final String profileId;
  final String supervisorNombreLegado;

  /// Si se pasa, el formulario abre en modo EDICIÓN precargado con estos
  /// datos (solo posible si `cambioExistente.procesado == false`).
  final CambioPuestoModel? cambioExistente;

  const NuevoCambioScreen({
    super.key,
    required this.profileId,
    required this.supervisorNombreLegado,
    this.cambioExistente,
  });

  bool get esEdicion => cambioExistente != null;

  @override
  State<NuevoCambioScreen> createState() => _NuevoCambioScreenState();
}

/// Estado de un par Departamento->Turno (hay dos instancias: anterior y nuevo).
class _CampoDeptoTurno {
  String? depto;
  String? turnoEtiqueta;
  bool deptoManual = false;
  bool turnoManual = false;
  final deptoManualCtrl = TextEditingController();
  final turnoManualCtrl = TextEditingController();
  final deptoBuscarCtrl = TextEditingController();
  final turnoBuscarCtrl = TextEditingController();
  final deptoFocus = FocusNode();
  final turnoFocus = FocusNode();

  void dispose() {
    deptoManualCtrl.dispose();
    turnoManualCtrl.dispose();
    deptoBuscarCtrl.dispose();
    turnoBuscarCtrl.dispose();
    deptoFocus.dispose();
    turnoFocus.dispose();
  }
}

class _NuevoCambioScreenState extends State<NuevoCambioScreen> {
  final _service = CambioPuestoService();
  final _catalogo = CatalogoEmpleadosService();

  final _empleadoNombreCtrl = TextEditingController();
  final _empleadoCedulaCtrl = TextEditingController();
  final _coberturaCtrl = TextEditingController();
  final _observacionesCtrl = TextEditingController();

  String _tipoRegistro = 'cambio'; // 'cambio' | 'otro'
  String? _motivo;
  DateTime _fechaCambio = DateTime.now();
  DateTime? _fechaHasta;

  final _ant = _CampoDeptoTurno();
  final _nue = _CampoDeptoTurno();

  bool _cargando = true;
  bool _guardando = false;
  Map<String, List<TurnoOpcion>> _mapa = {};
  CoordinadorPermisoModel? _permiso;

  List<EmpleadoSugerido> _sugerenciasEmpleado = [];
  bool _buscandoEmpleado = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _empleadoNombreCtrl.addListener(_onEmpleadoTextChanged);
    _cargarDatosIniciales();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _empleadoNombreCtrl.dispose();
    _empleadoCedulaCtrl.dispose();
    _coberturaCtrl.dispose();
    _observacionesCtrl.dispose();
    _ant.dispose();
    _nue.dispose();
    super.dispose();
  }

  Future<void> _cargarDatosIniciales() async {
    try {
      final mapa = await _catalogo.getMapaDepartamentoTurno();
      final permiso = await _service.getPermisoDeCoordinador(widget.profileId);
      if (!mounted) return;
      setState(() {
        _mapa = mapa;
        _permiso = permiso;
        _cargando = false;
      });
      if (widget.esEdicion) _precargarEdicion(widget.cambioExistente!);
    } catch (e) {
      print('❌ Error cargando datos iniciales de nuevo cambio: $e');
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  void _precargarEdicion(CambioPuestoModel c) {
    _empleadoNombreCtrl.text = c.empleadoNombre ?? '';
    _empleadoCedulaCtrl.text = c.cedula ?? '';
    _coberturaCtrl.text = c.cobertura ?? '';
    _observacionesCtrl.text = c.observaciones ?? '';
    _fechaCambio = c.fechaCambio;
    _fechaHasta = c.fechaHasta;
    final esOtro = CambioPuestoModel.motivosNoCambio.contains(c.motivo);
    _tipoRegistro = esOtro ? 'otro' : 'cambio';
    _motivo = c.motivo;

    setState(() {
      _ant.depto = c.departamentoAnterior;
      _ant.turnoEtiqueta = c.turnoAnteriorTexto;
      if (c.departamentoAnterior != null && !_mapa.containsKey(c.departamentoAnterior)) {
        _ant.deptoManual = true;
        _ant.deptoManualCtrl.text = c.departamentoAnterior ?? '';
      }
      _nue.depto = c.departamentoNuevo;
      _nue.turnoEtiqueta = c.turnoNuevoTexto;
      if (c.departamentoNuevo != null && !_mapa.containsKey(c.departamentoNuevo)) {
        _nue.deptoManual = true;
        _nue.deptoManualCtrl.text = c.departamentoNuevo ?? '';
      }
    });
  }

  void _onEmpleadoTextChanged() {
    _debounce?.cancel();
    final q = _empleadoNombreCtrl.text.trim();
    if (q.length < 3) {
      setState(() {
        _sugerenciasEmpleado = [];
        _buscandoEmpleado = false;
      });
      return;
    }
    setState(() => _buscandoEmpleado = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final resultados = await _catalogo.buscarEmpleados(q);
      if (!mounted) return;
      setState(() {
        _sugerenciasEmpleado = resultados;
        _buscandoEmpleado = false;
      });
    });
  }

  void _seleccionarEmpleado(EmpleadoSugerido e) {
    _empleadoNombreCtrl.removeListener(_onEmpleadoTextChanged);
    _empleadoNombreCtrl.text = e.nombre;
    _empleadoNombreCtrl.addListener(_onEmpleadoTextChanged);
    _empleadoCedulaCtrl.text = e.cedula;
    setState(() {
      _sugerenciasEmpleado = [];
      if (e.departamento.isNotEmpty && _mapa.containsKey(e.departamento)) {
        _ant.depto = e.departamento;
        _ant.deptoManual = false;
        final match = _mapa[e.departamento]!.where((t) => t.etiqueta == e.seccion);
        _ant.turnoEtiqueta = match.isNotEmpty ? match.first.etiqueta : null;
      }
    });
  }

  bool get _esMotivoCambio => CambioPuestoModel.motivosCambio.contains(_motivo);
  bool get _esMotivoNovedad => CambioPuestoModel.motivosNoCambio.contains(_motivo);

  List<String> get _departamentosDisponibles => _mapa.keys.toList()..sort();

  /// Departamentos que aún tienen al menos un turno permitido para el
  /// coordinador (solo aplica al lado NUEVO -- el permiso restringe qué
  /// puede asignar, no qué puede haber tenido antes).
  List<String> get _departamentosNuevoDisponibles {
    if (_permiso == null || _permiso!.sinRestriccion) return _departamentosDisponibles;
    return _departamentosDisponibles.where((d) {
      final turnos = _mapa[d] ?? [];
      return turnos.any((t) => t.codigo.isEmpty || _permiso!.puedeUsarTurno(t.codigo));
    }).toList();
  }

  List<TurnoOpcion> _turnosDe(String? depto, {required bool esNuevo}) {
    if (depto == null) return [];
    final todos = _mapa[depto] ?? [];
    if (!esNuevo || _permiso == null || _permiso!.sinRestriccion) return todos;
    // Si no se pudo resolver el código de una opción, se muestra igual
    // (mejor mostrar de más que ocultar por error de datos).
    return todos.where((t) => t.codigo.isEmpty || _permiso!.puedeUsarTurno(t.codigo)).toList();
  }

  String get _periodo => '${_fechaCambio.year}-${_fechaCambio.month.toString().padLeft(2, '0')}';

  int? get _diasFechaHasta {
    if (_fechaHasta == null) return null;
    return _fechaHasta!.difference(_fechaCambio).inDays + 1;
  }

  Future<void> _elegirFechaCambio() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: _fechaCambio,
      firstDate: DateTime(2022),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (fecha != null) setState(() => _fechaCambio = fecha);
  }

  Future<void> _elegirFechaHasta() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: _fechaHasta ?? _fechaCambio,
      firstDate: DateTime(2022),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (fecha != null) setState(() => _fechaHasta = fecha);
  }

  void _cambiarTipoRegistro(String tipo) {
    setState(() {
      _tipoRegistro = tipo;
      final lista = tipo == 'otro' ? CambioPuestoModel.motivosNoCambio : CambioPuestoModel.motivosCambio;
      if (_motivo != null && !lista.contains(_motivo)) _motivo = null;
      if (tipo != 'otro') {
        _fechaHasta = null;
        _coberturaCtrl.clear();
      }
    });
  }

  String _valorDepto(_CampoDeptoTurno c) => c.deptoManual ? c.deptoManualCtrl.text.trim() : (c.depto ?? '');
  String _valorTurno(_CampoDeptoTurno c) => c.turnoManual ? c.turnoManualCtrl.text.trim() : (c.turnoEtiqueta ?? '');

  String? _codigoTurno(_CampoDeptoTurno c) {
    if (c.turnoManual || c.depto == null || c.turnoEtiqueta == null) return null;
    final turnos = _mapa[c.depto] ?? [];
    final match = turnos.where((t) => t.etiqueta == c.turnoEtiqueta);
    return match.isNotEmpty && match.first.codigo.isNotEmpty ? match.first.codigo : null;
  }

  String _textoResumen() {
    final l = <String>[
      'CAMBIO DE PUESTO',
      'Empleado: ${_empleadoNombreCtrl.text}',
      'Cédula: ${_empleadoCedulaCtrl.text}',
      'Fecha: ${_fmt(_fechaCambio)}',
    ];
    if (_fechaHasta != null) {
      final dias = _diasFechaHasta!;
      l.add('Fecha hasta: ${_fmt(_fechaHasta!)} ($dias día${dias == 1 ? '' : 's'})');
    }
    l.addAll([
      'Departamento anterior: ${_valorDepto(_ant)}',
      'Turno anterior: ${_valorTurno(_ant)}',
      'Departamento nuevo: ${_valorDepto(_nue)}',
      'Turno nuevo: ${_valorTurno(_nue)}',
      'Motivo: ${_motivo ?? ''}',
    ]);
    if (_coberturaCtrl.text.trim().isNotEmpty) l.add('Cubierto por: ${_coberturaCtrl.text.trim()}');
    l.add('Observaciones: ${_observacionesCtrl.text}');
    return l.join('\n');
  }

  String _fmt(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Future<void> _copiarResumen() async {
    await Clipboard.setData(ClipboardData(text: _textoResumen()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copiado. Ya puedes pegarlo en el correo.'), backgroundColor: Colors.green),
    );
  }

  bool _validarFormulario() {
    if (_empleadoNombreCtrl.text.trim().isEmpty) {
      _mostrarError('El empleado es obligatorio');
      return false;
    }
    if (_motivo == null) {
      _mostrarError('Selecciona un motivo');
      return false;
    }
    if (_valorDepto(_ant).isEmpty) {
      _mostrarError('Departamento anterior es obligatorio');
      return false;
    }
    if (_esMotivoCambio && _valorDepto(_nue).isEmpty) {
      _mostrarError('Departamento nuevo es obligatorio');
      return false;
    }
    return true;
  }

  Future<void> _mostrarConfirmacionYGuardar() async {
    if (!_validarFormulario()) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar cambio'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.grey[100], borderRadius: BorderRadius.circular(6)),
                child: Text(_textoResumen()),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3CD),
                  border: Border.all(color: const Color(0xFFFFE69C)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('¿Está seguro que esto es correcto?', style: TextStyle(color: Color(0xFF856404), fontSize: 13)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Volver a editar')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sí, guardar')),
        ],
      ),
    );
    if (confirmar == true) await _guardar();
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);

    final cambio = CambioPuestoModel(
      id: widget.cambioExistente?.id,
      supervisorId: widget.profileId,
      supervisorNombre: widget.supervisorNombreLegado,
      empleadoCod: widget.cambioExistente?.empleadoCod ?? 'SIN_COD',
      empleadoNombre: _empleadoNombreCtrl.text.trim(),
      cedula: _empleadoCedulaCtrl.text.trim().isEmpty ? null : _empleadoCedulaCtrl.text.trim(),
      periodo: _periodo,
      fechaCambio: _fechaCambio,
      departamentoAnterior: _valorDepto(_ant).isEmpty ? null : _valorDepto(_ant),
      turnoAnteriorTexto: _valorTurno(_ant).isEmpty ? null : _valorTurno(_ant),
      turnoAnteriorCod: _codigoTurno(_ant),
      departamentoNuevo: _valorDepto(_nue).isEmpty ? null : _valorDepto(_nue),
      turnoNuevoTexto: _valorTurno(_nue).isEmpty ? null : _valorTurno(_nue),
      turnoNuevoCod: _codigoTurno(_nue),
      motivo: _motivo!,
      observaciones: _observacionesCtrl.text.trim().isEmpty ? null : _observacionesCtrl.text.trim(),
      procesado: false,
      fechaHasta: _esMotivoNovedad ? _fechaHasta : null,
      cobertura: _esMotivoNovedad && _coberturaCtrl.text.trim().isNotEmpty ? _coberturaCtrl.text.trim() : null,
    );

    final ok = widget.esEdicion
        ? await _service.actualizarCambio(widget.cambioExistente!.id!, cambio.toInsertMap())
        : (await _service.crearCambio(cambio)) != null;

    if (!mounted) return;
    setState(() => _guardando = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.esEdicion ? '✅ Cambio actualizado' : '✅ Cambio registrado correctamente'), backgroundColor: Colors.green),
      );
      Navigator.pop(context, true);
    } else {
      _mostrarError('No se pudo guardar el cambio. Intenta de nuevo.');
    }
  }

  Future<void> _eliminar() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar cambio'),
        content: const Text('¿Eliminar este cambio? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    final ok = await _service.eliminarCambio(widget.cambioExistente!.id!);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      _mostrarError('No se pudo eliminar');
    }
  }

  void _mostrarError(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensaje), backgroundColor: Colors.red));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.esEdicion ? 'Editar Cambio' : 'Nuevo Cambio de Puesto'),
        actions: [
          IconButton(icon: const Icon(Icons.copy), tooltip: 'Copiar resumen', onPressed: _copiarResumen),
          if (widget.esEdicion)
            IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), tooltip: 'Eliminar', onPressed: _eliminar),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _seccionTitulo('¿Qué tipo de registro es? *'),
                _selectorTipoRegistro(),
                const SizedBox(height: 20),
                _seccionTitulo('Fecha *'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${_fmt(_fechaCambio)}   ·   Período: $_periodo'),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: _elegirFechaCambio,
                ),
                const SizedBox(height: 20),
                _seccionTitulo('Motivo *'),
                _selectorMotivo(),
                const SizedBox(height: 20),
                _seccionTitulo('Empleado *'),
                _campoEmpleado(),
                const SizedBox(height: 8),
                TextField(
                  controller: _empleadoCedulaCtrl,
                  decoration: const InputDecoration(labelText: 'Cédula', border: OutlineInputBorder(), helperText: 'Automático o manual'),
                ),
                const SizedBox(height: 20),
                _seccionTitulo('Departamento y Turno Anterior *'),
                _campoDeptoTurno(_ant, esNuevo: false),
                const SizedBox(height: 20),
                _seccionTitulo(_esMotivoCambio ? 'Departamento y Turno Nuevo *' : 'Departamento y Turno Nuevo (si aplica)'),
                _campoDeptoTurno(_nue, esNuevo: true),
                if (_esMotivoNovedad) ...[
                  const SizedBox(height: 20),
                  _seccionTitulo('Detalle de la novedad'),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_fechaHasta == null
                        ? 'Fecha hasta (opcional)'
                        : 'Fecha hasta: ${_fmt(_fechaHasta!)}${_diasFechaHasta != null ? '  (${_diasFechaHasta! >= 1 ? "${_diasFechaHasta} día${_diasFechaHasta == 1 ? '' : 's'}" : "fecha anterior a la fecha desde"})' : ''}'),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: _elegirFechaHasta,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _coberturaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Cubierto por (si aplica, ej. vacaciones en puesto fijo)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                _seccionTitulo('Observaciones'),
                TextField(
                  controller: _observacionesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Detalle adicional'),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _copiarResumen,
                        icon: const Icon(Icons.copy),
                        label: const Text('Copiar'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _guardando ? null : _mostrarConfirmacionYGuardar,
                        style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                        child: _guardando
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(widget.esEdicion ? 'Actualizar' : 'Guardar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _seccionTitulo(String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A))),
      );

  Widget _selectorTipoRegistro() {
    return Column(
      children: [
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          value: 'cambio',
          groupValue: _tipoRegistro,
          title: const Text('Cambio de puesto / turno'),
          onChanged: (v) => _cambiarTipoRegistro(v!),
        ),
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          value: 'otro',
          groupValue: _tipoRegistro,
          title: const Text('Otro (ausencia, permiso, vacaciones, suspensión, etc.)'),
          onChanged: (v) => _cambiarTipoRegistro(v!),
        ),
      ],
    );
  }

  Widget _selectorMotivo() {
    final lista = _tipoRegistro == 'otro' ? CambioPuestoModel.motivosNoCambio : CambioPuestoModel.motivosCambio;
    return DropdownButtonFormField<String>(
      value: lista.contains(_motivo) ? _motivo : null,
      isExpanded: true,
      decoration: const InputDecoration(border: OutlineInputBorder()),
      items: lista.map((m) => DropdownMenuItem(value: m, child: _chipMotivo(m))).toList(),
      onChanged: (v) => setState(() => _motivo = v),
    );
  }

  Widget _chipMotivo(String motivo) {
    final color = Color(CambioPuestoModel.colorHexParaMotivo(motivo));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Flexible(child: Text(motivo, overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  Widget _campoEmpleado() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _empleadoNombreCtrl,
          decoration: InputDecoration(
            labelText: 'Apellidos y Nombres',
            border: const OutlineInputBorder(),
            suffixIcon: _buscandoEmpleado ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
          ),
        ),
        if (_sugerenciasEmpleado.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(6)),
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _sugerenciasEmpleado.length,
              itemBuilder: (context, i) {
                final e = _sugerenciasEmpleado[i];
                return ListTile(
                  dense: true,
                  title: Text(e.nombre),
                  subtitle: Text('${e.departamento} · ${e.seccion}', style: const TextStyle(fontSize: 11)),
                  onTap: () => _seleccionarEmpleado(e),
                );
              },
            ),
          )
        else if (!_buscandoEmpleado && _empleadoNombreCtrl.text.trim().length >= 3)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'No se encontró ningún empleado con ese nombre. Puedes escribir el nombre, la cédula y el resto de datos manualmente.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
      ],
    );
  }

  Widget _campoDeptoTurno(_CampoDeptoTurno c, {required bool esNuevo}) {
    final deptos = esNuevo ? _departamentosNuevoDisponibles : _departamentosDisponibles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _selectorBuscable(
          label: 'Departamento',
          opciones: deptos,
          valorActual: c.depto,
          manual: c.deptoManual,
          manualCtrl: c.deptoManualCtrl,
          buscarCtrl: c.deptoBuscarCtrl,
          onSeleccionar: (v) => setState(() {
            c.depto = v;
            c.turnoEtiqueta = null;
          }),
          onToggleManual: () => setState(() {
            c.deptoManual = !c.deptoManual;
            if (c.deptoManual) c.deptoManualCtrl.text = c.depto ?? '';
          }),
        ),
        const SizedBox(height: 10),
        _selectorBuscable(
          label: 'Turno',
          opciones: _turnosDe(c.depto, esNuevo: esNuevo).map((t) => t.etiqueta).toList(),
          valorActual: c.turnoEtiqueta,
          manual: c.turnoManual,
          manualCtrl: c.turnoManualCtrl,
          buscarCtrl: c.turnoBuscarCtrl,
          habilitado: c.deptoManual || c.depto != null,
          onSeleccionar: (v) => setState(() => c.turnoEtiqueta = v),
          onToggleManual: () => setState(() {
            c.turnoManual = !c.turnoManual;
            if (c.turnoManual) c.turnoManualCtrl.text = c.turnoEtiqueta ?? '';
          }),
        ),
        if (esNuevo && _permiso != null && !_permiso!.sinRestriccion && !c.turnoManual)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Solo se muestran los turnos permitidos para tu cuenta', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
          ),
      ],
    );
  }

  /// Campo tipo "dropdown buscable": un TextField de búsqueda que filtra una
  /// lista de opciones en vivo (equivalente a filtrarDepartamentos/
  /// filtrarSecciones del original), con toggle a texto libre manual
  /// ("no lo encuentro, escribir" -- bajo tu responsabilidad).
  Widget _selectorBuscable({
    required String label,
    required List<String> opciones,
    required String? valorActual,
    required bool manual,
    required TextEditingController manualCtrl,
    required TextEditingController buscarCtrl,
    required void Function(String) onSeleccionar,
    required VoidCallback onToggleManual,
    bool habilitado = true,
  }) {
    if (manual) {
      return TextField(
        controller: manualCtrl,
        decoration: InputDecoration(
          labelText: '$label (escrito a mano)',
          border: const OutlineInputBorder(),
          helperText: 'Escribe el $label exacto (bajo tu responsabilidad)',
          suffixIcon: IconButton(icon: const Icon(Icons.list), tooltip: 'Elegir de la lista', onPressed: onToggleManual),
        ),
      );
    }

    return StatefulBuilder(
      builder: (context, setLocalState) {
        final q = buscarCtrl.text.toUpperCase();
        final filtradas = q.isEmpty ? opciones : opciones.where((o) => o.toUpperCase().contains(q)).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: buscarCtrl,
              enabled: habilitado,
              decoration: InputDecoration(
                labelText: valorActual ?? label,
                labelStyle: valorActual != null ? const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold) : null,
                hintText: 'Buscar $label...',
                border: const OutlineInputBorder(),
                suffixIcon: TextButton(
                  onPressed: onToggleManual,
                  child: const Text('no lo encuentro', style: TextStyle(fontSize: 10)),
                ),
              ),
              onChanged: (_) => setLocalState(() {}),
            ),
            if (habilitado && buscarCtrl.text.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(6)),
                constraints: const BoxConstraints(maxHeight: 200),
                child: filtradas.isEmpty
                    ? const Padding(padding: EdgeInsets.all(12), child: Text('Sin resultados', style: TextStyle(color: Colors.grey)))
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtradas.length,
                        itemBuilder: (context, i) => ListTile(
                          dense: true,
                          title: Text(filtradas[i]),
                          onTap: () {
                            onSeleccionar(filtradas[i]);
                            buscarCtrl.clear();
                          },
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }
}
