import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as zip;
import 'package:excel/excel.dart';

class PassengerImportEntry {
  const PassengerImportEntry({
    required this.rowNumber,
    required this.fullName,
    required this.employeeNumber,
    this.identificationNumber,
    this.phone,
    this.email,
  });

  final int rowNumber;
  final String fullName;
  final String employeeNumber;
  final String? identificationNumber;
  final String? phone;
  final String? email;

  Map<String, dynamic> toInsert(String companyId) => {
    'company_id': companyId,
    'employee_number': employeeNumber,
    'full_name': fullName,
    'identification_number': identificationNumber,
    'phone': phone,
    'email': email,
    'is_active': true,
  };
}

class PassengerImportIssue {
  const PassengerImportIssue(this.rowNumber, this.message);

  final int rowNumber;
  final String message;
}

class PassengerImportPreview {
  const PassengerImportPreview({required this.rows, required this.issues});

  final List<PassengerImportEntry> rows;
  final List<PassengerImportIssue> issues;
}

PassengerImportPreview parsePassengerWorkbook(
  Uint8List bytes, {
  required Set<String> existingEmployeeNumbers,
  required Set<String> existingIdentificationNumbers,
}) {
  final workbook = Excel.decodeBytes(_normalizeCustomNumberFormatIds(bytes));
  if (workbook.tables.isEmpty) {
    throw const FormatException('El archivo no contiene hojas de Excel.');
  }
  final sheet = workbook.tables[workbook.tables.keys.first];
  if (sheet == null || sheet.rows.isEmpty) {
    throw const FormatException('La primera hoja está vacía.');
  }

  final headers = sheet.rows.first
      .map<String>((cell) => _normalizeHeader(_cellText(cell?.value)))
      .toList();
  final nameIndex = _findHeader(headers, const [
    'nombre',
    'nombre completo',
    'full name',
    'name',
  ]);
  final employeeNumberIndex = _findHeader(headers, const [
    'numero empleado',
    'numero de empleado',
    'codigo empleado',
    'employee number',
    'employee id',
  ]);
  final identificationIndex = _findHeader(headers, const [
    'identificacion',
    'numero id',
    'numero de id',
    'cedula',
    'documento',
    'identification number',
  ]);
  final phoneIndex = _findHeader(headers, const [
    'telefono',
    'numero telefono',
    'numero de telefono',
    'phone',
    'phone number',
  ]);
  final emailIndex = _findHeader(headers, const [
    'correo',
    'correo electronico',
    'email',
    'e mail',
  ]);

  if (nameIndex == null) {
    throw const FormatException(
      'No encontré la columna “Nombre completo”. Descarga y usa la plantilla.',
    );
  }
  if (employeeNumberIndex == null && identificationIndex == null) {
    throw const FormatException(
      'Incluye la columna “Número de empleado” o “Identificación”.',
    );
  }

  final rows = <PassengerImportEntry>[];
  final issues = <PassengerImportIssue>[];
  final seenNumbers = {...existingEmployeeNumbers};
  final seenIds = {...existingIdentificationNumbers};
  final dataRows = sheet.rows.skip(1).toList();
  for (var index = 0; index < dataRows.length; index++) {
    final row = dataRows[index];
    final rowNumber = index + 2;
    if (row.every((cell) => _cellText(cell?.value).isEmpty)) continue;
    if (rows.length + issues.length >= 500) {
      issues.add(
        PassengerImportIssue(
          rowNumber,
          'El límite es de 500 pasajeros por importación.',
        ),
      );
      break;
    }

    String read(int? column) => column == null || column >= row.length
        ? ''
        : _cellText(row[column]?.value);

    final fullName = read(nameIndex).trim();
    final suppliedNumber = read(employeeNumberIndex).trim();
    final identification = _optional(read(identificationIndex));
    final employeeNumber = suppliedNumber.isNotEmpty
        ? suppliedNumber
        : identification ?? '';
    final phone = _optional(read(phoneIndex));
    final email = _optional(read(emailIndex))?.toLowerCase();
    if (fullName.isEmpty) {
      issues.add(PassengerImportIssue(rowNumber, 'Falta el nombre completo.'));
      continue;
    }
    if (employeeNumber.isEmpty) {
      issues.add(
        PassengerImportIssue(
          rowNumber,
          'Falta el número de empleado o de identificación.',
        ),
      );
      continue;
    }
    if (email != null &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      issues.add(PassengerImportIssue(rowNumber, 'El correo no es válido.'));
      continue;
    }
    final numberKey = employeeNumber.toLowerCase();
    final idKey = identification?.toLowerCase();
    if (seenNumbers.contains(numberKey)) {
      issues.add(
        PassengerImportIssue(
          rowNumber,
          'El número de empleado está repetido en la empresa o en el archivo.',
        ),
      );
      continue;
    }
    if (idKey != null && seenIds.contains(idKey)) {
      issues.add(
        PassengerImportIssue(
          rowNumber,
          'La identificación está repetida en la empresa o en el archivo.',
        ),
      );
      continue;
    }
    seenNumbers.add(numberKey);
    if (idKey != null) seenIds.add(idKey);
    rows.add(
      PassengerImportEntry(
        rowNumber: rowNumber,
        fullName: fullName,
        employeeNumber: employeeNumber,
        identificationNumber: identification,
        phone: phone,
        email: email,
      ),
    );
  }
  return PassengerImportPreview(rows: rows, issues: issues);
}

Uint8List _normalizeCustomNumberFormatIds(Uint8List bytes) {
  final workbookArchive = zip.ZipDecoder().decodeBytes(bytes);
  final stylesIndex = workbookArchive.files.indexWhere(
    (file) => file.name == 'xl/styles.xml',
  );
  if (stylesIndex < 0) return bytes;

  final stylesFile = workbookArchive[stylesIndex];
  final originalStyles = utf8.decode(stylesFile.content as List<int>);
  final formatIds = <int, int>{};
  final formatTagPattern = RegExp(r'<numFmt\b[^>]*>');
  final existingFormatIds = formatTagPattern
      .allMatches(originalStyles)
      .map((match) => match.group(0)!)
      .map((tag) => RegExp(r'\bnumFmtId="(\d+)"').firstMatch(tag))
      .whereType<RegExpMatch>()
      .map((match) => int.parse(match.group(1)!))
      .where((id) => id >= 164);
  var nextFormatId = existingFormatIds.isEmpty
      ? 164
      : existingFormatIds.reduce((a, b) => a > b ? a : b) + 1;
  var normalizedStyles = originalStyles.replaceAllMapped(formatTagPattern, (
    match,
  ) {
    final tag = match.group(0)!;
    final idMatch = RegExp(r'\bnumFmtId="(\d+)"').firstMatch(tag);
    if (idMatch == null) return tag;
    final formatId = int.parse(idMatch.group(1)!);
    if (formatId >= 164) return tag;
    final normalizedId = formatIds.putIfAbsent(formatId, () => nextFormatId++);
    return tag.replaceFirst('numFmtId="$formatId"', 'numFmtId="$normalizedId"');
  });
  if (formatIds.isEmpty) return bytes;

  normalizedStyles = normalizedStyles.replaceAllMapped(RegExp(r'<xf\b[^>]*>'), (
    match,
  ) {
    final tag = match.group(0)!;
    final idMatch = RegExp(r'\bnumFmtId="(\d+)"').firstMatch(tag);
    if (idMatch == null) return tag;
    final normalizedId = formatIds[int.parse(idMatch.group(1)!)];
    if (normalizedId == null) return tag;
    return tag.replaceFirst(
      'numFmtId="${idMatch.group(1)}"',
      'numFmtId="$normalizedId"',
    );
  });

  final normalizedBytes = Uint8List.fromList(utf8.encode(normalizedStyles));
  workbookArchive[stylesIndex] = zip.ArchiveFile(
    stylesFile.name,
    normalizedBytes.length,
    normalizedBytes,
    zip.ArchiveFile.DEFLATE,
  );
  final encoded = zip.ZipEncoder().encode(workbookArchive);
  return encoded == null ? bytes : Uint8List.fromList(encoded);
}

String _cellText(CellValue? value) => switch (value) {
  null => '',
  TextCellValue() => value.value.toString(),
  IntCellValue() => value.value.toString(),
  DoubleCellValue() => value.value.toString(),
  BoolCellValue() => value.value.toString(),
  FormulaCellValue() => value.formula,
  DateCellValue() => value.asDateTimeLocal().toIso8601String(),
  TimeCellValue() => '${value.hour}:${value.minute}',
  DateTimeCellValue() => value.asDateTimeLocal().toIso8601String(),
};

String _normalizeHeader(String value) {
  final lowered = value.trim().toLowerCase();
  const replacements = {
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  var normalized = lowered;
  for (final replacement in replacements.entries) {
    normalized = normalized.replaceAll(replacement.key, replacement.value);
  }
  return normalized.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

int? _findHeader(List<String> headers, List<String> aliases) {
  final normalizedAliases = aliases.map(_normalizeHeader).toSet();
  for (var index = 0; index < headers.length; index++) {
    if (normalizedAliases.contains(headers[index])) return index;
  }
  return null;
}

String? _optional(String value) => value.trim().isEmpty ? null : value.trim();
