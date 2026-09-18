import 'package:flutter/material.dart';
import '../models/cambio_puesto_model.dart';
import '../services/cambio_puesto_service.dart';
import 'nuevo_cambio_screen.dart';

/// Lista de "mis cambios" de un coordinador.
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
  List<CambioPuestoModel> _cambios = [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final cambios = await _service.getMisCambios(widget.profileId);
      if (!mounted) return;
      setState(() {
        _cambios = cambios;
        _cargando = false;
      });
    } catch (e) {
      print('❌ Error cargando historial de cambios de puesto: $e');
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  Future<void> _irANuevoCambio() async {
    final creado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NuevoCambioScreen(
          profileId: widget.profileId,
          supervisorNombreLegado: widget.supervisorNombreLegado,
        ),
      ),
    );
    if (creado == true) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mis cambios de puesto')),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _cambios.isEmpty
              ? _estadoVacio()
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _cambios.length,
                    itemBuilder: (context, i) => _cardCambio(_cambios[i]),
                  ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _irANuevoCambio,
        backgroundColor: const Color(0xFF1E3A8A),
        child: const Icon(Icons.add, color: Colors.white),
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
                      'Todavía no has registrado ningún cambio de puesto',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: Colors.grey[600]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Usa el botón "+" para crear el primero',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Colors.grey[500]),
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
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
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
              ],
            ),
            const SizedBox(height: 6),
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
                  child: Text(
                    c.motivo,
                    style: TextStyle(color: colorMotivo, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${c.fechaCambio.day}/${c.fechaCambio.month}/${c.fechaCambio.year} · ${c.periodo}',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
            if (c.esMotivoCambio && (c.turnoNuevoTexto != null || c.departamentoNuevo != null))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  [
                    if (c.departamentoNuevo != null) c.departamentoNuevo,
                    if (c.turnoNuevoTexto != null) c.turnoNuevoTexto,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (c.observaciones != null && c.observaciones!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  c.observaciones!,
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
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
