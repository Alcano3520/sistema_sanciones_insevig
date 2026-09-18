import 'package:flutter/material.dart';
import '../models/cambio_puesto_model.dart';
import '../models/coordinador_permiso_model.dart';
import '../models/sec_turno_model.dart';
import '../services/cambio_puesto_service.dart';

/// Formulario para que un coordinador registre un cambio de puesto/turno o
/// una novedad (vacaciones, permiso, etc.).
class NuevoCambioScreen extends StatefulWidget {
  final String profileId;
  final String supervisorNombreLegado;

  const NuevoCambioScreen({
    super.key,
    required this.profileId,
    required this.supervisorNombreLegado,
  });

  @override
  State<NuevoCambioScreen> createState() => _NuevoCambioScreenState();
}

class _NuevoCambioScreenState extends State<NuevoCambioScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = CambioPuestoService();

  // TODO: cuando haya un catálogo de empleados conectado a este módulo,
  // reemplazar este campo libre por un autocompletado (mismo patrón que
  // EmpleadoSearchField del módulo de sanciones).
  final _empleadoCtrl = TextEditingController();
  final _empleadoCodCtrl = TextEditingController();
  final _departamentoCtrl = TextEditingController();
  final _observacionesCtrl = TextEditingController();
  final _coberturaCtrl = TextEditingController();

  String? _motivo;
  DateTime _fechaCambio = DateTime.now();
  DateTime? _fechaHasta;
  String? _turnoNuevoCod;

  bool _cargandoTurnos = true;
  bool _guardando = false;
  List<SecTurnoModel> _turnos = [];
  CoordinadorPermisoModel? _permiso;

  @override
  void initState() {
    super.initState();
    _cargarDatosIniciales();
  }

  @override
  void dispose() {
    _empleadoCtrl.dispose();
    _empleadoCodCtrl.dispose();
    _departamentoCtrl.dispose();
    _observacionesCtrl.dispose();
    _coberturaCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDatosIniciales() async {
    try {
      final turnos = await _service.getTurnos();
      final permiso = await _service.getPermisoDeCoordinador(widget.profileId);
      if (!mounted) return;
      setState(() {
        _turnos = turnos;
        _permiso = permiso;
        _cargandoTurnos = false;
      });
    } catch (e) {
      print('❌ Error cargando datos iniciales de nuevo cambio: $e');
      if (!mounted) return;
      setState(() => _cargandoTurnos = false);
    }
  }

  bool get _esMotivoCambio => _motivo != null && CambioPuestoModel.motivosCambio.contains(_motivo);
  bool get _esMotivoNovedad => _motivo != null && CambioPuestoModel.motivosNoCambio.contains(_motivo);

  List<SecTurnoModel> get _turnosDisponibles {
    if (_permiso == null || _permiso!.sinRestriccion) return _turnos;
    return _turnos.where((t) => _permiso!.puedeUsarTurno(t.codigo)).toList();
  }

  String get _periodo =>
      '${_fechaCambio.year}-${_fechaCambio.month.toString().padLeft(2, '0')}';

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

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    if (_motivo == null) {
      _mostrarError('Selecciona un motivo');
      return;
    }
    if (_esMotivoCambio && _turnoNuevoCod == null) {
      _mostrarError('Selecciona el turno nuevo');
      return;
    }

    setState(() => _guardando = true);

    final turnoElegido = _turnos.where((t) => t.codigo == _turnoNuevoCod).toList();

    final cambio = CambioPuestoModel(
      supervisorId: widget.profileId,
      supervisorNombre: widget.supervisorNombreLegado,
      empleadoCod: _empleadoCodCtrl.text.trim().isEmpty ? 'SIN_COD' : _empleadoCodCtrl.text.trim(),
      empleadoNombre: _empleadoCtrl.text.trim(),
      periodo: _periodo,
      fechaCambio: _fechaCambio,
      turnoNuevoCod: _esMotivoCambio ? _turnoNuevoCod : null,
      turnoNuevoTexto: _esMotivoCambio && turnoElegido.isNotEmpty ? turnoElegido.first.nombreSinSueldo : null,
      departamentoNuevo: _departamentoCtrl.text.trim().isEmpty ? null : _departamentoCtrl.text.trim(),
      motivo: _motivo!,
      observaciones: _observacionesCtrl.text.trim().isEmpty ? null : _observacionesCtrl.text.trim(),
      procesado: false,
      fechaHasta: _esMotivoNovedad ? _fechaHasta : null,
      cobertura: _esMotivoNovedad && _coberturaCtrl.text.trim().isNotEmpty ? _coberturaCtrl.text.trim() : null,
    );

    final id = await _service.crearCambio(cambio);

    if (!mounted) return;
    setState(() => _guardando = false);

    if (id != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ Cambio registrado correctamente'), backgroundColor: Colors.green),
      );
      Navigator.pop(context, true);
    } else {
      _mostrarError('No se pudo guardar el cambio. Intenta de nuevo.');
    }
  }

  void _mostrarError(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo cambio de puesto')),
      body: _cargandoTurnos
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _seccionTitulo('Empleado'),
                  TextFormField(
                    controller: _empleadoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del empleado *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _empleadoCodCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Código de empleado (opcional)',
                      border: OutlineInputBorder(),
                      helperText: 'Si no lo conoces, deja vacío',
                    ),
                  ),
                  const SizedBox(height: 20),
                  _seccionTitulo('Motivo'),
                  _selectorMotivo(),
                  const SizedBox(height: 20),
                  _seccionTitulo('Fecha'),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Fecha del cambio: ${_fechaCambio.day}/${_fechaCambio.month}/${_fechaCambio.year}'),
                    subtitle: Text('Periodo: $_periodo'),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: _elegirFechaCambio,
                  ),
                  if (_esMotivoCambio) ...[
                    const SizedBox(height: 20),
                    _seccionTitulo('Turno nuevo'),
                    DropdownButtonFormField<String>(
                      value: _turnoNuevoCod,
                      isExpanded: true,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                      items: _turnosDisponibles
                          .map((t) => DropdownMenuItem(
                                value: t.codigo,
                                child: Text(t.nombreSinSueldo, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _turnoNuevoCod = v),
                      validator: (v) => _esMotivoCambio && v == null ? 'Requerido' : null,
                    ),
                    if (_permiso != null && !_permiso!.sinRestriccion)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Solo se muestran los turnos permitidos para tu cuenta (${_turnosDisponibles.length})',
                          style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                        ),
                      ),
                  ],
                  if (_esMotivoCambio || _esMotivoNovedad) ...[
                    const SizedBox(height: 20),
                    _seccionTitulo(_esMotivoCambio ? 'Departamento nuevo' : 'Departamento (opcional)'),
                    TextFormField(
                      controller: _departamentoCtrl,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                    ),
                  ],
                  if (_esMotivoNovedad) ...[
                    const SizedBox(height: 20),
                    _seccionTitulo('Detalle de la novedad'),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_fechaHasta == null
                          ? 'Fecha hasta (opcional)'
                          : 'Fecha hasta: ${_fechaHasta!.day}/${_fechaHasta!.month}/${_fechaHasta!.year}'),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: _elegirFechaHasta,
                    ),
                    TextFormField(
                      controller: _coberturaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cobertura (quién cubre el puesto, opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _seccionTitulo('Observaciones'),
                  TextFormField(
                    controller: _observacionesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _guardando ? null : _guardar,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: _guardando
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Guardar cambio'),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _seccionTitulo(String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A))),
      );

  Widget _selectorMotivo() {
    return DropdownButtonFormField<String>(
      value: _motivo,
      isExpanded: true,
      decoration: const InputDecoration(border: OutlineInputBorder()),
      items: [
        const DropdownMenuItem(enabled: false, child: Text('— Cambio de puesto/turno —', style: TextStyle(fontWeight: FontWeight.bold))),
        ...CambioPuestoModel.motivosCambio.map((m) => DropdownMenuItem(value: m, child: _chipMotivo(m))),
        const DropdownMenuItem(enabled: false, child: Text('— Otra novedad —', style: TextStyle(fontWeight: FontWeight.bold))),
        ...CambioPuestoModel.motivosNoCambio.map((m) => DropdownMenuItem(value: m, child: _chipMotivo(m))),
      ],
      onChanged: (v) => setState(() => _motivo = v),
      validator: (v) => v == null ? 'Selecciona un motivo' : null,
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
}
