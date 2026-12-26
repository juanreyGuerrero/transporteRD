import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transporte/utils/passenger_spreadsheet.dart';

Uint8List _buildWorkbook(List<List<String>> rows) {
  final excel = Excel.createExcel();
  final sheet = excel[excel.getDefaultSheet()!];
  for (final row in rows) {
    sheet.appendRow(row.map((cell) => TextCellValue(cell)).toList());
  }
  return Uint8List.fromList(excel.encode()!);
}

void main() {
  group('parsePassengerWorkbook', () {
    test('parses valid passenger rows and detects duplicates', () {
      final bytes = _buildWorkbook([
        ['Nombre', 'Codigo empleado', 'Identificacion', 'Telefono', 'Correo'],
        ['Ana Perez', 'EMP-001', '001-1111111-1', '8095550101', 'ana@example.com'],
        ['Luis Gomez', 'EMP-001', '001-2222222-2', '8095550102', 'luis@example.com'],
      ]);

      final preview = parsePassengerWorkbook(
        bytes,
        existingEmployeeNumbers: {'EMP-999'},
        existingIdentificationNumbers: {},
      );

      expect(preview.rows, hasLength(1));
      expect(preview.rows.first.fullName, 'Ana Perez');
      expect(preview.rows.first.employeeNumber, 'EMP-001');
      expect(preview.issues, hasLength(1));
      expect(preview.issues.first.rowNumber, 3);
    });
  });
}
