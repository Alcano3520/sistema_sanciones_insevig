import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/cambio_puesto_model.dart';
import '../services/cambio_puesto_service.dart';
import '../services/catalogo_empleados_service.dart';
import 'nuevo_cambio_screen.dart';

/// Lista de "mis cambios" de un coordinador, con filtros (estado, fecha
/// desde, buscar por nombre) y edición inline -- port fiel de
/// `coordinador.html` (tabla + `aplicarFiltros`).
class HistorialCambiosScreen extends StatefulWidget {
  final String profileId;
  final String supervisorNombreLegado;

  const HistorialCambiosScreen({
    super.key,
    required this.profileId,
    required this.supervisorNombreLegado,
  });

  @override
  State<HistorialCambiosScreen> createState() => _HistorialCambiosScreenState();
}

class _HistorialCambiosScreenState extends State<HistorialCambiosScreen> {
  final _service = CambioPuestoService();
  bool _cargando = true;
  List<CambioPuestoModel> _todos = [];

  // Filtros
  String _filtroEstado = ''; // '', 'FALSE', 'TRUE'
  DateTime? _filtroFecha;
  final _filtroNombreCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _filtroNombreCtrl.addListener(() => setState(() {}));
    _cargar();
  }

  @override
  void dispose() {
    _filtroNombreCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final cambios = await _service.getMisCambios(widget.profileId);
      if (!mounted) return;
      setState(() {
        _todos = cambios;
        _cargando = false;
      });
    } catch (e) {
      print('❌ Error cargando historial de cambios de puesto: $e');
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  List<CambioPuestoModel> get _filtrados {
    return _todos.where((c) {
      if (_filtroEstado == 'FALSE' && c.procesado) return false;
      if (_filtroEstado == 'TRUE' && !c.procesado) return false;
      if (_filtroFecha != null && c.fechaCambio.isBefore(_filtroFecha!)) return false;
      final nombre = _filtroNombreCtrl.text.trim().toLowerCase();
      if (nombre.isNotEmpty && !(c.empleadoNombre ?? '').toLowerCase().contains(nombre)) return false;
      return true;
    }).toList();
  }

  Future<void> _irANuevoCambio({CambioPuestoModel? paraEditar}) async {
    final resultado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NuevoCambioScreen(
          profileId: widget.profileId,
          supervisorNombreLegado: widget.supervisorNombreLegado,
          cambioExistente: paraEditar,
        ),
      ),
    );
    if (resultado == true) _cargar();
  }

  String _fmt(DateTime d) => '${d.day}/${d.month}/${d.year}';

  String _textoResumen(CambioPuestoModel c) {
    final l = <String>[
      'CAMBIO DE PUESTO',
      'Empleado: ${c.empleadoNombre ?? ''}',
      'Cédula: ${c.cedula ?? ''}',
      'Fecha: ${_fmt(c.fechaCambio)}',
    ];
    if (c.fechaHasta != null) {
      final dias = c.fechaHasta!.difference(c.fechaCambio).inDays + 1;
      l.add('Fecha hasta: ${_fmt(c.fechaHasta!)} ($dias día${dias == 1 ? '' : 's'})');
    }
    l.addAll([
      'Departamento anterior: ${CatalogoEmpleadosService.quitarSueldo(c.departamentoAnterior ?? '')}',
      'Turno anterior: ${CatalogoEmpleadosService.quitarSueldo(c.turnoAnteriorTexto ?? '')}',
      'Departamento nuevo: ${CatalogoEmpleadosService.quitarSueldo(c.departamentoNuevo ?? '')}',
      'Turno nuevo: ${CatalogoEmpleadosService.quitarSueldo(c.turnoNuevoTexto ?? '')}',
      'Motivo: ${c.motivo}',
    ]);
    if ((c.cobertura ?? '').isNotEmpty) l.add('Cubierto por: ${c.cobertura}');
    l.add('Observaciones: ${c.observaciones ?? ''}');
    return l.join('\n');
  }

  Future<void> _copiar(CambioPuestoModel c) async {
    await Clipboard.setData(ClipboardData(text: _textoResumen(c)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copiado. Ya puedes pegarlo en el correo.'), backgroundColor: Colors.green),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis cambios de puesto'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _cargar)],
      ),
      body: Column(
        children: [
          _barraFiltros(),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _filtrados.isEmpty
                    ? _estadoVacio()
                    : RefreshIndicator(
                        onRefresh: _cargar,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _filtrados.length,
                          itemBuilder: (context, i) => _cardCambio(_filtrados[i]),
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _irANuevoCambio(),
        backgroundColor: const Color(0xFF1E3A8A),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _barraFiltros() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.grey[100],
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              initialValue: _filtroEstado,
              decoration: const InputDecoration(labelText: 'Estado', isDense: true, border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: '', child: Text('Todos')),
                DropdownMenuItem(value: 'FALSE', child: Text('Pendiente')),
                DropdownMenuItem(value: 'TRUE', child: Text('Procesado')),
              ],
              onChanged: (v) => setState(() => _filtroEstado = v ?? ''),
            ),
          ),
          SizedBox(
            width: 160,
            child: InkWell(
              onTap: () async {
                final f = await showDatePicker(
                  context: context,
                  initialDate: _filtroFecha ?? DateTime.now(),
                  firstDate: DateTime(2022),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                setState(() => _filtroFecha = f);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Desde',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _filtroFecha != null
                      ? IconButton(icon: const Icon(Icons.clear, size: 16), onPressed: () => setState(() => _filtroFecha = null))
                      : const Icon(Icons.calendar_today, size: 16),
                ),
                child: Text(_filtroFecha != null ? _fmt(_filtroFecha!) : ''),
              ),
            ),
          ),
          SizedBox(
            width: 200,
            child: TextField(
              controller: _filtroNombreCtrl,
              decoration: const InputDecoration(labelText: 'Buscar', hintText: 'Nombre...', isDense: true, border: OutlineInputBorder()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _estadoVacio() {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.swap_horiz, size: 64, color: Colors.grey[400]),
                    const SizedBox(height: 16),
                    Text(
                      _todos.isEmpty ? 'Todavía no has registrado ningún cambio de puesto' : 'No hay cambios que coincidan con los filtros',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardCambio(CambioPuestoModel c) {
    final colorMotivo = Color(c.colorMotivoHex);
    final editable = !c.procesado;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: editable ? () => _irANuevoCambio(paraEditar: c) : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c.empleadoNombre?.isNotEmpty == true ? c.empleadoNombre! : c.empleadoCod,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _chipEstado(c.procesado),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    tooltip: 'Copiar',
                    onPressed: () => _copiar(c),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorMotivo.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorMotivo),
                    ),
                    child: Text(c.motivo, style: TextStyle(color: colorMotivo, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('${_fmt(c.fechaCambio)} · ${c.periodo} · Cédula: ${c.cedula ?? "-"}', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
              if ((c.departamentoAnterior ?? '').isNotEmpty || (c.turnoAnteriorTexto ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Antes: ${CatalogoEmpleadosService.quitarSueldo(c.departamentoAnterior ?? '')} · ${CatalogoEmpleadosService.quitarSueldo(c.turnoAnteriorTexto ?? '')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if ((c.departamentoNuevo ?? '').isNotEmpty || (c.turnoNuevoTexto ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Nuevo: ${CatalogoEmpleadosService.quitarSueldo(c.departamentoNuevo ?? '')} · ${CatalogoEmpleadosService.quitarSueldo(c.turnoNuevoTexto ?? '')}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              if ((c.observaciones ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(c.observaciones!, style: TextStyle(fontSize: 12, color: Colors.grey[700]), maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              if (!editable)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Ya procesado por RRHH -- no editable', style: TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipEstado(bool procesado) {
    final color = procesado ? Colors.green : Colors.orange;
    final texto = procesado ? 'Procesado' : 'Pendiente';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }
}
