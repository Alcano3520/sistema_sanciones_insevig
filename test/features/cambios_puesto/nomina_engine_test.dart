import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_sanciones_insevig/features/cambios_puesto/logic/nomina_engine.dart';
import 'package:sistema_sanciones_insevig/features/cambios_puesto/models/cambio_puesto_model.dart';
import 'package:sistema_sanciones_insevig/features/cambios_puesto/models/sec_turno_model.dart';

void main() {
  group('roundBankers', () {
    test('redondea .5 al par mas cercano (round-half-to-even)', () {
      expect(roundBankers(2.5), 2);
      expect(roundBankers(3.5), 4);
      expect(roundBankers(0.5), 0);
      expect(roundBankers(1.5), 2);
    });

    test('redondea normal fuera de .5', () {
      expect(roundBankers(2.4), 2);
      expect(roundBankers(2.6), 3);
    });
  });

  final catalogo = [
    const SecTurnoModel(id: 1, codigo: '009', nombre: '12H6D \$901 INC-FR ADEPASA (2026)', horasMes25: 0, horasMes50: 73, horasMes100: 30),
    const SecTurnoModel(id: 2, codigo: '023', nombre: '24H5D \$814 INC-FR GAMMA FIJO (2026)', horasMes25: 0, horasMes50: 60, horasMes100: 20),
  ];

  group('horasSegmento', () {
    test('prorratea horas del mes segun dias / 30', () {
      final h = horasSegmento(catalogo[0], 15);
      // 73 * 15 / 30 = 36.5 -> banker's rounding -> 36
      expect(h['horas50'], 36);
      // 30 * 15 / 30 = 15
      expect(h['horas100'], 15);
    });
  });

  group('calcularReporte -- caso simple (un solo cambio a mitad de mes)', () {
    final cambio = CambioPuestoModel(
      empleadoCod: '4888',
      periodo: '2026-04',
      fechaCambio: DateTime(2026, 4, 16),
      turnoAnteriorCod: '009',
      departamentoAnterior: 'DEPTO A',
      turnoNuevoCod: '023',
      departamentoNuevo: 'DEPTO B',
      motivo: 'ROTACION DE PERSONAL',
    );

    final reporte = calcularReporte(
      cambio: cambio,
      cambiosDelMismoPeriodo: [cambio],
      catalogoSecciones: catalogo,
    );

    test('genera 2 segmentos (antes y despues del cambio)', () {
      expect(reporte.esEstimado, isTrue);
      expect(reporte.segmentos.length, 2);
    });

    test('el dia del cambio es el PRIMER dia del tramo nuevo (medio-abierto)', () {
      final tramo1 = reporte.segmentos[0];
      final tramo2 = reporte.segmentos[1];
      expect(tramo1.diaDel, 1);
      expect(tramo1.diaAl, 15); // [1,16) -> muestra hasta el 15
      expect(tramo2.diaDel, 16);
      expect(tramo2.diaAl, 30); // [16,31) -> muestra hasta el 30
    });

    test('los dias de los tramos suman 30 (dias_mes)', () {
      final totales = totalesSegmentos(reporte.segmentos);
      expect(totales['dias'], 30);
    });

    test('el texto del reporte incluye el sufijo obligatorio de estimado', () {
      expect(textoReporte(reporte), contains('ESTIMADO con meses de 30'));
    });
  });

  group('calcularReporte -- turno sin codigo / no encontrado', () {
    test('turno nuevo vacio genera segmento placeholder pero no rompe el calculo', () {
      final cambio = CambioPuestoModel(
        empleadoCod: 'SIN_COD',
        periodo: '2026-04',
        fechaCambio: DateTime(2026, 4, 10),
        turnoAnteriorCod: '009',
        turnoNuevoCod: null,
        motivo: 'VACACIONES',
      );
      final reporte = calcularReporte(cambio: cambio, cambiosDelMismoPeriodo: [cambio], catalogoSecciones: catalogo);
      expect(reporte.segmentos.any((s) => s.turnoNombre == '(sin código de turno)'), isTrue);
      expect(reporte.advertencias, isNotEmpty);
    });

    test('codigo de turno inexistente en catalogo tambien genera placeholder', () {
      final cambio = CambioPuestoModel(
        empleadoCod: '1234',
        periodo: '2026-04',
        fechaCambio: DateTime(2026, 4, 5),
        turnoAnteriorCod: '009',
        turnoNuevoCod: '999',
        motivo: 'CAMBIO DE AREA',
      );
      final reporte = calcularReporte(cambio: cambio, cambiosDelMismoPeriodo: [cambio], catalogoSecciones: catalogo);
      expect(reporte.segmentos.any((s) => s.turnoNombre.contains("no encontrado")), isTrue);
    });
  });

  group('calcularReporte -- dos cambios el mismo dia (tramo de 0 dias se descarta)', () {
    test('no genera un segmento de 0 dias', () {
      final c1 = CambioPuestoModel(
        id: 1,
        empleadoCod: '555',
        periodo: '2026-05',
        fechaCambio: DateTime(2026, 5, 10),
        turnoAnteriorCod: '009',
        turnoNuevoCod: '023',
        motivo: 'CAMBIO DE AREA',
      );
      final c2 = CambioPuestoModel(
        id: 2,
        empleadoCod: '555',
        periodo: '2026-05',
        fechaCambio: DateTime(2026, 5, 10),
        turnoAnteriorCod: '023',
        turnoNuevoCod: '009',
        motivo: 'CAMBIO DE AREA',
      );
      final reporte = calcularReporte(cambio: c2, cambiosDelMismoPeriodo: [c1, c2], catalogoSecciones: catalogo);
      // dias totales siguen sumando 30 (ningun hueco), y ningun segmento con dias=0
      expect(reporte.segmentos.every((s) => s.dias > 0), isTrue);
      expect(totalesSegmentos(reporte.segmentos)['dias'], 30);
    });
  });

  group('ediciones manuales', () {
    test('recalcularSegmentoTurno devuelve null si el codigo no existe', () {
      final seg = segmentoManual('009', 10, catalogo)!;
      expect(recalcularSegmentoTurno(seg, '999', catalogo), isNull);
    });

    test('recalcularSegmentoDias reusa el factor guardado sin tocar el catalogo', () {
      final seg = segmentoManual('009', 30, catalogo)!;
      final recalculado = recalcularSegmentoDias(seg, 15);
      expect(recalculado.horas50, 36); // 73*15/30 = 36.5 -> 36 (banker's)
    });

    test('cambiarDepartamentoSegmento no afecta las horas', () {
      final seg = segmentoManual('009', 30, catalogo)!;
      final editado = cambiarDepartamentoSegmento(seg, 'NUEVO DEPTO');
      expect(editado.departamento, 'NUEVO DEPTO');
      expect(editado.horas50, seg.horas50);
    });
  });
}
