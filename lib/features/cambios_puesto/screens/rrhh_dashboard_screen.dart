import 'package:flutter/material.dart';
import '../models/cambio_puesto_model.dart';
import '../services/cambio_puesto_service.dart';
import 'procesar_cambio_screen.dart';

/// Dashboard de RRHH: cambios de puesto/novedades pendientes de procesar.
class RrhhDashboardScreen extends StatefulWidget {
  final String procesadoPor;
  final String procesadoRol;

  const RrhhDashboardScreen({super.key, required this.procesadoPor, this.procesadoRol = 'rrhh'});

  @override
  State<RrhhDashboardScreen> createState() => _RrhhDashboardScreenState();
}

class _RrhhDashboardScreenState extends State<RrhhDashboardScreen>
    with SingleTickerProviderStateMixin {
  final _service = CambioPuestoService();
  late TabController _tabController;

  bool _cargando = true;
  List<CambioPuestoModel> _pendientes = [];
  final Set<int> _seleccionados = {};
  bool _procesandoLote = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() => setState(() => _seleccionados.clear()));
    _cargar();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  List<CambioPuestoModel> get _cambiosReales =>
      _pendientes.where((c) => c.esMotivoCambio).toList();

  List<CambioPuestoModel> get _otrasNovedades =>
      _pendientes.where((c) => !c.esMotivoCambio).toList();

  List<CambioPuestoModel> get _visibles =>
      _tabController.index == 0 ? _cambiosReales : _otrasNovedades;

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final pendientes = await _service.getTodos(
        soloPendientes: true,
        rrhhUsername: widget.procesadoPor,
        rrhhRol: widget.procesadoRol,
      );
      if (!mounted) return;
      setState(() {
        _pendientes = pendientes;
        _seleccionados.clear();
        _cargando = false;
      });
    } catch (e) {
      print('❌ Error cargando pendientes RRHH: $e');
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  void _toggleSeleccionarTodos() {
    final visibles = _visibles.where((c) => c.id != null).map((c) => c.id!).toSet();
    setState(() {
      if (_seleccionados.containsAll(visibles) && visibles.isNotEmpty) {
        _seleccionados.removeAll(visibles);
      } else {
        _seleccionados.addAll(visibles);
      }
    });
  }

  Future<void> _procesarSeleccionados() async {
    if (_seleccionados.isEmpty) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Procesar en lote'),
        content: Text(
            '¿Marcar ${_seleccionados.length} cambio(s) como procesados sin observaciones individuales?\n\n'
            'Si alguno necesita revisión de horas o comentario específico, procésalo individual desde la lista.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Procesar todos')),
        ],
      ),
    );
    if (confirmar != true) return;

    setState(() => _procesandoLote = true);
    var exitosos = 0;
    for (final id in _seleccionados.toList()) {
      final ok = await _service.procesarCambio(
        id,
        procesadoPor: widget.procesadoPor,
        procesadoRol: widget.procesadoRol,
      );
      if (ok) exitosos++;
    }
    if (!mounted) return;
    setState(() => _procesandoLote = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('✅ Procesados $exitosos de ${_seleccionados.length}')),
    );
    _cargar();
  }

  Future<void> _abrirDetalle(CambioPuestoModel cambio) async {
    final procesado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProcesarCambioScreen(
          cambio: cambio,
          procesadoPor: widget.procesadoPor,
          procesadoRol: widget.procesadoRol,
        ),
      ),
    );
    if (procesado == true) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final hayVisibles = _visibles.isNotEmpty;
    final todosSeleccionados = hayVisibles &&
        _visibles.where((c) => c.id != null).every((c) => _seleccionados.contains(c.id));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cambios de puesto — RRHH'),
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: 'Cambios reales (${_cambiosReales.length})'),
            Tab(text: 'Otras novedades (${_otrasNovedades.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (hayVisibles)
            Container(
              color: const Color(0xFFEFF3FA),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Checkbox(value: todosSeleccionados, onChanged: (_) => _toggleSeleccionarTodos()),
                  const Flexible(
                    child: Text('Seleccionar todos', overflow: TextOverflow.ellipsis),
                  ),
                  const Spacer(),
                  if (_seleccionados.isNotEmpty)
                    ElevatedButton.icon(
                      onPressed: _procesandoLote ? null : _procesarSeleccionados,
                      icon: _procesandoLote
                          ? const SizedBox(
                              height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.done_all, size: 18),
                      label: Text('Procesar (${_seleccionados.length})'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : !hayVisibles
                    ? _estadoVacio()
                    : RefreshIndicator(
                        onRefresh: _cargar,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _visibles.length,
                          itemBuilder: (context, i) => _cardCambio(_visibles[i]),
                        ),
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle_outline, size: 64, color: Colors.grey[400]),
                  const SizedBox(height: 16),
                  Text('No hay pendientes en esta pestaña', style: TextStyle(color: Colors.grey[600])),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardCambio(CambioPuestoModel c) {
    final colorMotivo = Color(c.colorMotivoHex);
    final seleccionado = c.id != null && _seleccionados.contains(c.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _abrirDetalle(c),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: seleccionado,
                onChanged: c.id == null
                    ? null
                    : (v) => setState(() {
                          if (v == true) {
                            _seleccionados.add(c.id!);
                          } else {
                            _seleccionados.remove(c.id!);
                          }
                        }),
              ),
              Expanded(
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
                        Icon(Icons.chevron_right, color: Colors.grey[400]),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: colorMotivo.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colorMotivo),
                      ),
                      child: Text(c.motivo,
                          style: TextStyle(color: colorMotivo, fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${c.fechaCambio.day}/${c.fechaCambio.month}/${c.fechaCambio.year} · ${c.periodo} · '
                      '${c.supervisorNombre ?? "sin coordinador"}',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
