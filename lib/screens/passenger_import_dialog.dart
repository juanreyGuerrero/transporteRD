import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/passenger_spreadsheet.dart';

class PassengerImportDialog extends StatefulWidget {
  const PassengerImportDialog({
    super.key,
    required this.companies,
    required this.passengers,
    required this.onImport,
  });

  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> passengers;
  final Future<String> Function(
    String companyId,
    List<PassengerImportEntry> rows,
  )
  onImport;

  @override
  State<PassengerImportDialog> createState() => _PassengerImportDialogState();
}

class _PassengerImportDialogState extends State<PassengerImportDialog> {
  String? _companyId;
  PassengerImportPreview? _preview;
  bool _isReading = false;
  bool _isImporting = false;
  bool _isDownloading = false;
  String? _error;
  String? _result;

  List<Map<String, dynamic>> get _activeCompanies => widget.companies
      .where((company) => company['is_active'] == true)
      .toList();

  @override
  void initState() {
    super.initState();
    final active = _activeCompanies;
    if (active.length == 1) _companyId = active.single['id'] as String;
  }

  Future<void> _downloadTemplate() async {
    setState(() {
      _isDownloading = true;
      _error = null;
    });
    try {
      final workbook = Excel.createExcel();
      workbook.rename('Sheet1', 'Pasajeros');
      final passengers = workbook['Pasajeros'];
      passengers.appendRow([
        TextCellValue('Nombre completo'),
        TextCellValue('Número de empleado'),
        TextCellValue('Identificación'),
        TextCellValue('Teléfono'),
        TextCellValue('Correo electrónico'),
      ]);
      final instructions = workbook['Instrucciones'];
      instructions.appendRow([TextCellValue('Importación de pasajeros')]);
      instructions.appendRow([
        TextCellValue('El nombre completo es obligatorio.'),
      ]);
      instructions.appendRow([
        TextCellValue(
          'Incluye número de empleado o identificación; al menos uno es obligatorio.',
        ),
      ]);
      instructions.appendRow([
        TextCellValue('Teléfono y correo son opcionales.'),
      ]);
      instructions.appendRow([
        TextCellValue(
          'Guarda teléfono e identificación como texto para conservar ceros iniciales.',
        ),
      ]);
      instructions.appendRow([
        TextCellValue(
          'La empresa se selecciona en la aplicación. Máximo 500 filas por importación.',
        ),
      ]);
      final bytes = workbook.encode();
      if (bytes == null)
        throw const FormatException('No se pudo crear el Excel.');
      await FileSaver.instance.saveFile(
        name: 'plantilla_pasajeros',
        bytes: Uint8List.fromList(bytes),
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _pickWorkbook() async {
    if (_companyId == null) {
      setState(() => _error = 'Selecciona la empresa de estos pasajeros.');
      return;
    }
    setState(() {
      _isReading = true;
      _error = null;
      _result = null;
    });
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        allowMultiple: false,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null) {
        throw const FormatException('No pude leer el contenido del archivo.');
      }
      final existing = widget.passengers.where(
        (passenger) => passenger['company_id'] == _companyId,
      );
      final preview = parsePassengerWorkbook(
        bytes,
        existingEmployeeNumbers: existing
            .map((passenger) => '${passenger['employee_number']}'.toLowerCase())
            .toSet(),
        existingIdentificationNumbers: existing
            .map((passenger) => '${passenger['identification_number'] ?? ''}')
            .where((value) => value.isNotEmpty)
            .map((value) => value.toLowerCase())
            .toSet(),
      );
      if (mounted) setState(() => _preview = preview);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo leer el Excel: $error');
    } finally {
      if (mounted) setState(() => _isReading = false);
    }
  }

  Future<void> _importRows() async {
    final companyId = _companyId;
    final rows = _preview?.rows ?? const <PassengerImportEntry>[];
    if (companyId == null || rows.isEmpty) return;
    setState(() {
      _isImporting = true;
      _error = null;
    });
    try {
      final result = await widget.onImport(companyId, rows);
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted)
        setState(() => _error = 'No se completó la importación: $error');
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCompanies = _activeCompanies;
    final preview = _preview;
    return AlertDialog(
      title: const Text('Importar pasajeros'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Descarga la plantilla, complétala y súbela para revisar los datos antes de crear pasajeros.',
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                initialValue: _companyId,
                decoration: const InputDecoration(labelText: 'Empresa'),
                items: activeCompanies
                    .map(
                      (company) => DropdownMenuItem(
                        value: company['id'] as String,
                        child: Text(company['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: _isReading || _isImporting
                    ? null
                    : (value) => setState(() {
                        _companyId = value;
                        _preview = null;
                      }),
                validator: (value) =>
                    value == null ? 'Selecciona empresa' : null,
              ),
              if (activeCompanies.length > 1) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: _isDownloading ? null : _downloadTemplate,
                  icon: _isDownloading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined),
                  label: const Text('Descargar plantilla Excel'),
                ),
                const SizedBox(height: AppSpacing.xs),
                OutlinedButton.icon(
                  onPressed: _isReading ? null : _pickWorkbook,
                  icon: _isReading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file_outlined),
                  label: const Text('Seleccionar archivo .xlsx'),
                ),
              ] else ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isDownloading ? null : _downloadTemplate,
                        icon: _isDownloading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_outlined),
                        label: const Text('Plantilla'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isReading ? null : _pickWorkbook,
                        icon: _isReading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.upload_file_outlined),
                        label: const Text('Elegir Excel'),
                      ),
                    ),
                  ],
                ),
              ],
              if (preview != null) ...[
                const SizedBox(height: AppSpacing.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${preview.rows.length} pasajeros listos para crear',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (preview.issues.isNotEmpty)
                          Text(
                            '${preview.issues.length} filas requieren revisión.',
                          ),
                        const SizedBox(height: AppSpacing.sm),
                        for (final row in preview.rows.take(4))
                          Text('${row.fullName} · ${row.employeeNumber}'),
                        if (preview.rows.length > 4)
                          Text('Y ${preview.rows.length - 4} más…'),
                        if (preview.issues.isNotEmpty) ...[
                          const Divider(),
                          for (final issue in preview.issues.take(6))
                            Text('Fila ${issue.rowNumber}: ${issue.message}'),
                          if (preview.issues.length > 6)
                            Text('Y ${preview.issues.length - 6} errores más…'),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(_result!, style: const TextStyle(color: AppColors.navy)),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isImporting ? null : () => Navigator.pop(context),
          child: Text(_result == null ? 'Cerrar' : 'Listo'),
        ),
        if (_result == null)
          FilledButton.icon(
            onPressed: _isImporting || preview == null || preview.rows.isEmpty
                ? null
                : _importRows,
            icon: _isImporting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.person_add_alt_1),
            label: Text('Crear ${preview?.rows.length ?? 0} pasajeros'),
          ),
      ],
    );
  }
}
