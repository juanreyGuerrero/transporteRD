import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../widgets/app_components.dart';

const _supportBucket = 'support-attachments';

class SupportCenterScreen extends StatefulWidget {
  const SupportCenterScreen({
    super.key,
    required this.client,
    this.operatorMode = false,
  });

  final SupabaseClient client;
  final bool operatorMode;

  @override
  State<SupportCenterScreen> createState() => _SupportCenterScreenState();
}

class _SupportCenterScreenState extends State<SupportCenterScreen> {
  String? _profileId;
  String? _companyId;
  String? _employeeId;
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _cases = [];
  List<Map<String, dynamic>> _trips = [];
  Map<String, Map<String, dynamic>> _employees = {};
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) unawaited(widget.client.removeChannel(channel));
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    final user = widget.client.auth.currentUser;
    if (user == null) {
      _setError('Inicia sesión para consultar los reportes.');
      return;
    }
    try {
      final profile = await widget.client
          .from('profiles')
          .select('id, company_id, employee_id, role, is_active')
          .eq('id', user.id)
          .maybeSingle();
      final companyId = profile?['company_id'] as String?;
      final employeeId = profile?['employee_id'] as String?;
      final role = profile?['role'] as String?;
      if (profile == null ||
          profile['is_active'] != true ||
          companyId == null) {
        _setError('No se encontró un perfil activo para consultar reportes.');
        return;
      }
      if (widget.operatorMode && role != 'operator' && role != 'admin') {
        _setError('Esta bandeja es para conductores y operadores.');
        return;
      }
      if (!widget.operatorMode && (role != 'employee' || employeeId == null)) {
        _setError('Esta pantalla es para pasajeros activos.');
        return;
      }

      var caseQuery = widget.client
          .from('support_cases')
          .select(
            'id, company_id, trip_id, employee_id, passenger_profile_id, '
            'assigned_to, subject, description, status, created_at',
          );
      caseQuery = widget.operatorMode
          ? caseQuery.eq('company_id', companyId)
          : caseQuery.eq('passenger_profile_id', user.id);
      final cases = List<Map<String, dynamic>>.from(
        await caseQuery.order('created_at', ascending: false),
      );

      List<Map<String, dynamic>> trips = [];
      Map<String, Map<String, dynamic>> employees = {};
      if (widget.operatorMode) {
        final rows = await widget.client
            .from('employees')
            .select('id, full_name, employee_number')
            .eq('company_id', companyId);
        employees = {
          for (final row in rows)
            row['id'] as String: Map<String, dynamic>.from(row),
        };
      } else {
        final rows = await widget.client
            .from('trips')
            .select('id, trip_type, occurred_at, destination_label, voided_at')
            .eq('employee_id', employeeId!)
            .order('occurred_at', ascending: false)
            .limit(50);
        trips = List<Map<String, dynamic>>.from(rows)
            .where((trip) => trip['voided_at'] == null)
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _profileId = user.id;
        _companyId = companyId;
        _employeeId = employeeId;
        _cases = cases;
        _trips = trips;
        _employees = employees;
        _isLoading = false;
      });
      _subscribe(user.id, companyId);
    } on PostgrestException catch (error) {
      _setError(error.message);
    }
  }

  void _subscribe(String profileId, String companyId) {
    if (_channel != null) return;
    final column = widget.operatorMode ? 'company_id' : 'passenger_profile_id';
    final value = widget.operatorMode ? companyId : profileId;
    _channel = widget.client
        .channel(
          'support-cases-${widget.operatorMode ? 'operator' : profileId}',
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'support_cases',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: column,
            value: value,
          ),
          callback: (_) => unawaited(_load()),
        )
        .subscribe();
  }

  void _setError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _isLoading = false;
    });
  }

  String _tripLabel(Map<String, dynamic> trip) {
    final destination = (trip['destination_label'] as String? ?? '').trim();
    final time = DateTime.tryParse(trip['occurred_at'] as String? ?? '');
    final date = time == null
        ? 'Fecha no disponible'
        : '${time.day.toString().padLeft(2, '0')}/'
              '${time.month.toString().padLeft(2, '0')}/${time.year}';
    return '${trip['trip_type']} · $date'
        '${destination.isEmpty ? '' : ' · $destination'}';
  }

  Future<void> _newReport() async {
    if (_trips.isEmpty || _employeeId == null || _companyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tienes traslados para reportar.')),
      );
      return;
    }
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NewSupportCaseScreen(
          client: widget.client,
          trips: _trips,
          companyId: _companyId!,
          employeeId: _employeeId!,
          profileId: _profileId!,
        ),
      ),
    );
    if (created == true) await _load();
  }

  Future<void> _openCase(Map<String, dynamic> supportCase) async {
    final isPassenger = !widget.operatorMode;
    if (isPassenger && supportCase['status'] != 'chat_open') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El conductor aún no ha respondido.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SupportConversationScreen(
          client: widget.client,
          supportCase: supportCase,
          operatorMode: widget.operatorMode,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: AppStatePanel(
            title: 'No se pudo cargar soporte',
            message: _error!,
            icon: Icons.support_agent_rounded,
            actionLabel: 'Reintentar',
            onAction: _load,
          ),
        ),
      );
    }
    return Scaffold(
      floatingActionButton: widget.operatorMode
          ? null
          : FloatingActionButton.extended(
              onPressed: _newReport,
              icon: const Icon(Icons.report_problem_outlined),
              label: const Text('Reportar un problema'),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _cases.isEmpty
            ? ListView(
                padding: const EdgeInsets.all(AppSpacing.xl),
                children: [
                  const SizedBox(height: 80),
                  Icon(
                    Icons.support_agent_rounded,
                    size: 52,
                    color: AppColors.mutedGold,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    widget.operatorMode
                        ? 'No hay reportes pendientes.'
                        : 'Aquí aparecerán tus reportes.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (!widget.operatorMode) ...[
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                      'Si olvidaste algo en el vehículo, puedes reportarlo aquí.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 100),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                itemCount: _cases.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = _cases[index];
                  final employee = _employees[item['employee_id'] as String?];
                  final name = employee?['full_name'] as String?;
                  final status = item['status'] as String?;
                  final waiting = status == 'awaiting_response';
                  final subtitle = widget.operatorMode
                      ? '${name ?? 'Pasajero'} · ${_tripLabelFromCase(item)}'
                      : waiting
                      ? 'Enviado · esperando respuesta del conductor'
                      : 'El conductor respondió · toca para abrir el chat';
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: waiting
                            ? AppColors.warningSurface
                            : AppColors.successSurface,
                        child: Icon(
                          waiting
                              ? Icons.mark_chat_unread_outlined
                              : Icons.forum_outlined,
                          color: waiting ? AppColors.warning : AppColors.green,
                        ),
                      ),
                      title: Text(
                        item['subject'] as String? ?? 'Reporte',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Icon(
                        widget.operatorMode || !waiting
                            ? Icons.chevron_right_rounded
                            : Icons.schedule_rounded,
                      ),
                      onTap: () => _openCase(item),
                    ),
                  );
                },
              ),
      ),
    );
  }

  String _tripLabelFromCase(Map<String, dynamic> item) {
    final tripId = item['trip_id'] as String?;
    final trip = _trips.where((row) => row['id'] == tripId).firstOrNull;
    if (trip == null) {
      return tripId == null
          ? 'Traslado relacionado'
          : 'Traslado ${tripId.substring(0, 8)}';
    }
    return _tripLabel(trip);
  }
}

class NewSupportCaseScreen extends StatefulWidget {
  const NewSupportCaseScreen({
    super.key,
    required this.client,
    required this.trips,
    required this.companyId,
    required this.employeeId,
    required this.profileId,
    this.initialTripId,
  });

  final SupabaseClient client;
  final List<Map<String, dynamic>> trips;
  final String companyId;
  final String employeeId;
  final String profileId;
  final String? initialTripId;

  @override
  State<NewSupportCaseScreen> createState() => _NewSupportCaseScreenState();
}

class _NewSupportCaseScreenState extends State<NewSupportCaseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _description = TextEditingController();
  String? _tripId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _tripId = widget.initialTripId;
  }

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _tripId == null) return;
    setState(() => _saving = true);
    try {
      await widget.client.from('support_cases').insert({
        'company_id': widget.companyId,
        'trip_id': _tripId,
        'employee_id': widget.employeeId,
        'passenger_profile_id': widget.profileId,
        'subject': _subject.text.trim(),
        'description': _description.text.trim(),
      });
      if (!mounted) return;
      Navigator.pop(context, true);
    } on PostgrestException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo enviar: ${error.message}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reportar un problema')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              const Text(
                'Cuéntale al conductor qué ocurrió. El reporte quedará ligado al traslado.',
              ),
              const SizedBox(height: AppSpacing.lg),
              DropdownButtonFormField<String>(
                initialValue: _tripId,
                decoration: const InputDecoration(
                  labelText: 'Traslado relacionado',
                  prefixIcon: Icon(Icons.route_outlined),
                ),
                items: [
                  for (final trip in widget.trips)
                    DropdownMenuItem(
                      value: trip['id'] as String,
                      child: Text(
                        _labelForTrip(trip),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _tripId = value),
                validator: (value) =>
                    value == null ? 'Selecciona el traslado.' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _subject,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Asunto',
                  hintText: 'Ejemplo: Olvidé una mochila',
                  prefixIcon: Icon(Icons.short_text_rounded),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Escribe el asunto.'
                    : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _description,
                minLines: 4,
                maxLines: 7,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Describe brevemente el problema',
                  alignLabelWithHint: true,
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Describe brevemente lo ocurrido.'
                    : null,
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                onPressed: _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(_saving ? 'Enviando…' : 'Enviar reporte'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _labelForTrip(Map<String, dynamic> trip) {
    final time = DateTime.tryParse(trip['occurred_at'] as String? ?? '');
    final date = time == null
        ? 'Fecha no disponible'
        : '${time.day.toString().padLeft(2, '0')}/'
              '${time.month.toString().padLeft(2, '0')}/${time.year}';
    final destination = (trip['destination_label'] as String? ?? '').trim();
    return '${trip['trip_type']} · $date'
        '${destination.isEmpty ? '' : ' · $destination'}';
  }
}

class SupportConversationScreen extends StatefulWidget {
  const SupportConversationScreen({
    super.key,
    required this.client,
    required this.supportCase,
    required this.operatorMode,
  });

  final SupabaseClient client;
  final Map<String, dynamic> supportCase;
  final bool operatorMode;

  @override
  State<SupportConversationScreen> createState() =>
      _SupportConversationScreenState();
}

class _SupportConversationScreenState extends State<SupportConversationScreen> {
  final _message = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  PlatformFile? _attachment;
  Uint8List? _attachmentBytes;
  bool _loading = true;
  bool _sending = false;
  RealtimeChannel? _channel;

  String get _caseId => widget.supportCase['id'] as String;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMessages());
    _channel = widget.client
        .channel('support-chat-$_caseId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'support_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'case_id',
            value: _caseId,
          ),
          callback: (_) => unawaited(_loadMessages()),
        )
        .subscribe();
  }

  @override
  void dispose() {
    _message.dispose();
    final channel = _channel;
    if (channel != null) unawaited(widget.client.removeChannel(channel));
    super.dispose();
  }

  Future<void> _loadMessages() async {
    try {
      final rows = await widget.client
          .from('support_messages')
          .select(
            'id, sender_profile_id, body, attachment_path, attachment_name, created_at',
          )
          .eq('case_id', _caseId)
          .order('created_at');
      if (!mounted) return;
      setState(() {
        _messages = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cargar el chat: ${error.message}')),
      );
    }
  }

  Future<void> _pickImage() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'heic'],
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La imagen debe pesar menos de 5 MB.')),
      );
      return;
    }
    setState(() {
      _attachment = file;
      _attachmentBytes = bytes;
    });
  }

  String _mimeType(PlatformFile file) {
    switch ((file.extension ?? '').toLowerCase()) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'heic':
        return 'image/heic';
      default:
        return 'image/jpeg';
    }
  }

  Future<void> _send() async {
    final body = _message.text.trim();
    final file = _attachment;
    if (_sending || (body.isEmpty && file == null)) return;
    setState(() => _sending = true);
    String? path;
    String? contentType;
    try {
      if (file != null) {
        final bytes = _attachmentBytes;
        if (bytes == null) {
          throw const FormatException('No se pudo leer la imagen.');
        }
        contentType = _mimeType(file);
        final safeName = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        path =
            '$_caseId/${widget.client.auth.currentUser!.id}/'
            '${DateTime.now().microsecondsSinceEpoch}_$safeName';
        await widget.client.storage
            .from(_supportBucket)
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: contentType, upsert: false),
            );
      }
      await widget.client.from('support_messages').insert({
        'case_id': _caseId,
        'sender_profile_id': widget.client.auth.currentUser!.id,
        'body': body.isEmpty ? null : body,
        'attachment_path': path,
        'attachment_name': file?.name,
        'content_type': contentType,
      });
      if (!mounted) return;
      _message.clear();
      setState(() {
        _attachment = null;
        _attachmentBytes = null;
      });
      await _loadMessages();
    } on PostgrestException catch (error) {
      if (path != null) {
        await widget.client.storage.from(_supportBucket).remove([path]);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo enviar: ${error.message}')),
        );
      }
    } on StorageException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo adjuntar la imagen: ${error.message}'),
          ),
        );
      }
    } on FormatException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<String> _signedImageUrl(String path) =>
      widget.client.storage.from(_supportBucket).createSignedUrl(path, 600);

  @override
  Widget build(BuildContext context) {
    final currentId = widget.client.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.supportCase['subject'] as String? ?? 'Reporte'),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Align(
                        alignment: widget.operatorMode
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: _Bubble(
                          mine: !widget.operatorMode,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.operatorMode
                                    ? 'Reporte del pasajero'
                                    : 'Tu reporte',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(color: AppColors.mutedGold),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                widget.supportCase['description'] as String? ??
                                    '',
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      for (final item in _messages) ...[
                        Align(
                          alignment: item['sender_profile_id'] == currentId
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: _Bubble(
                            mine: item['sender_profile_id'] == currentId,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if ((item['body'] as String? ?? '').isNotEmpty)
                                  Text(item['body'] as String),
                                if (item['attachment_path'] is String) ...[
                                  if ((item['body'] as String? ?? '')
                                      .isNotEmpty)
                                    const SizedBox(height: AppSpacing.sm),
                                  _messageImage(
                                    item['attachment_path'] as String,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ],
                  ),
          ),
          if (_attachmentBytes != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Image.memory(
                    _attachmentBytes!,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _attachment!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar imagen',
                    onPressed: () => setState(() {
                      _attachment = null;
                      _attachmentBytes = null;
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Adjuntar imagen',
                    onPressed: _sending ? null : _pickImage,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _message,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Escribe una respuesta…',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Enviar',
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageImage(String path) {
    return FutureBuilder<String>(
      future: _signedImageUrl(path),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 180,
            height: 120,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Image.network(
            snapshot.data!,
            width: 220,
            height: 180,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                const Text('No se pudo cargar la imagen.'),
          ),
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.child});

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: mine ? AppColors.raisedSurface : AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: child,
    );
  }
}
