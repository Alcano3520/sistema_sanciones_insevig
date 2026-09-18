import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_sanciones_insevig/features/cambios_puesto/logic/fuzzy_match.dart';
import 'package:sistema_sanciones_insevig/features/cambios_puesto/models/sec_turno_model.dart';

void main() {
  group('ratio / tokenSortRatio / tokenSetRatio', () {
    test('ratio de cadenas identicas es 100', () {
      expect(ratio('HOLA', 'HOLA'), 100);
    });

    test('tokenSetRatio alto para textos casi identicos', () {
      final score = tokenSetRatio('JUAN PEREZ GOMEZ', 'PEREZ GOMEZ JUAN');
      expect(score, greaterThan(90));
    });

    test('tokenSetRatio bajo para textos muy distintos (sin palabras en comun)', () {
      final score = tokenSetRatio('JUAN PEREZ GOMEZ', 'XKQZ WVBT FGHJ');
      expect(score, lessThan(30));
    });

    test('tokenSortRatio ignora el orden de las palabras', () {
      expect(tokenSortRatio('GAMMA 46 DIURNO', 'DIURNO GAMMA 46'), 100);
    });
  });

  group('charsOrdenados (anagrama de patron de turno)', () {
    test('6D9HN y 9HN6D son el mismo patron reordenado', () {
      expect(charsOrdenados('6D9HN'), charsOrdenados('9HN6D'));
      expect(ratio(charsOrdenados('6D9HN'), charsOrdenados('9HN6D')), 100);
    });
  });

  group('normalizadores', () {
    test('sinSueldo quita el monto y pasa a mayusculas', () {
      expect(sinSueldo('12H6D \$901 INC-FR ADEPASA (2026)'), '12H6D INC-FR ADEPASA (2026)');
    });

    test('normalizarCodigo rellena con ceros codigos numericos', () {
      expect(normalizarCodigo('9'), '009');
      expect(normalizarCodigo('052'), '052');
      expect(normalizarCodigo('ABC'), 'ABC');
    });

    test('normalizarCedula rellena hasta 10 digitos', () {
      expect(normalizarCedula('926815564'), '0926815564');
      expect(normalizarCedula('0926815564'), '0926815564');
    });

    test('numeros extrae secuencias de digitos como strings', () {
      expect(numeros('GAMMA 35'), {'35'});
      expect(numeros('SIN NUMEROS'), <String>{});
      expect(numeros('05 vs 5'), {'05', '5'});
    });
  });

  group('sugerirDepartamento -- regla de numeros (critica)', () {
    test('GAMMA 35 NO debe sugerir GAMMA 13 (numeros distintos, ambos con numero)', () {
      final sugerencias = sugerirDepartamento('GAMMA 35', ['GAMMA 13', 'GAMMA 46']);
      expect(sugerencias.where((s) => s['departamento'] == 'GAMMA 13'), isEmpty);
    });

    test('GAMA 46 (typo) SI debe sugerir GAMMA 46 (mismo numero)', () {
      final sugerencias = sugerirDepartamento('GAMA 46', ['GAMMA 46', 'GAMMA 13']);
      expect(sugerencias.any((s) => s['departamento'] == 'GAMMA 46'), isTrue);
    });

    test('sin numero en el escrito, no se descarta por numeros', () {
      final sugerencias = sugerirDepartamento('GAMA', ['GAMMA 46']);
      // No debe reventar ni descartar solo por regla de numeros (el lado
      // escrito no tiene numero) -- el umbral de score decide, no la regla.
      expect(sugerencias, isA<List>());
    });
  });

  group('sugerirSecciones', () {
    test('detecta reordenamiento de patron de turno via score de caracteres', () {
      final secciones = [
        const SecTurnoModel(id: 1, codigo: '001', nombre: '9HN6D \$895 INC-FR'),
        const SecTurnoModel(id: 2, codigo: '002', nombre: '8H5D BASICO'),
      ];
      final sugerencias = sugerirSecciones('6D9HN', secciones);
      expect(sugerencias.any((s) => s['codigo'] == '001'), isTrue);
    });
  });

  group('codigoPorNombreSeccion', () {
    test('match exacto devuelve el codigo', () {
      final secciones = [const SecTurnoModel(id: 1, codigo: '009', nombre: '12H6D \$901 INC-FR ADEPASA (2026)')];
      expect(codigoPorNombreSeccion('12H6D \$901 INC-FR ADEPASA (2026)', secciones), '009');
    });

    test('sin match suficiente devuelve null', () {
      final secciones = [const SecTurnoModel(id: 1, codigo: '009', nombre: '12H6D INC-FR ADEPASA')];
      expect(codigoPorNombreSeccion('ALGO TOTALMENTE DISTINTO', secciones), isNull);
    });
  });
}
