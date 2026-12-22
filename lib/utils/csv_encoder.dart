String encodeCsvRows(Iterable<List<Object?>> rows) {
  return rows
      .map((row) => row.map(_encodeCsvCell).join(','))
      .join('\r\n');
}

String _encodeCsvCell(Object? value) {
  var text = value?.toString() ?? '';
  if (RegExp(r'^[\s]*[=+\-@]').hasMatch(text)) {
    text = "'$text";
  }
  return '"${text.replaceAll('"', '""')}"';
}
