import 'package:flutter_test/flutter_test.dart';
import 'package:transporte/utils/csv_encoder.dart';

void main() {
  test('quotes CSV fields and escapes embedded quotes and line breaks', () {
    expect(
      encodeCsvRows([
        ['Nombre', 'Motivo'],
        ['Juan, Rey', 'Dijo "cancelar"\npor cambio'],
      ]),
      '"Nombre","Motivo"\r\n"Juan, Rey","Dijo ""cancelar""\npor cambio"',
    );
  });

  test('neutralizes spreadsheet formulas in CSV fields', () {
    expect(
      encodeCsvRows([
        ['=HYPERLINK("bad")'],
      ]),
      '"\'=HYPERLINK(""bad"")"',
    );
  });
}
