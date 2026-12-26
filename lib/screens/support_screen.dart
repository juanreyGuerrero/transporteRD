import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../services/profile_service.dart';
import '../services/support_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_components.dart';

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
      final profile = await ProfileService(widget.client).fetchProfile(user.id);
      final companyId = profile?['company_id'] as String?;
      final employeeId = profile?['employee_id'] as String?;
      final role = profile?['role'] as String?;
      final isGlobalAdmin = role == 'global_admin';
      if (profile == null ||
          profile['is_active'] != true ||
          (!isGlobalAdmin && companyId == null)) {
        _setError('No se encontró un perfil activo para consultar reportes.');
        return;
      }
      if (widget.operatorMode &&
          role != 'operator' &&
          role != 'admin' &&
          !isGlobalAdmin) {
        _setError('Esta bandeja es para operadores y administradores.');
        return;
      }
      if (!widget.operatorMode && (role != 'employee' || employeeId == null)) {
        _setError('Esta pantalla es para pasajeros activos.');
        return;
      }

      final supportService = SupportService(widget.client);
      final cases = await supportService.fetchCases(
        operatorMode: widget.operatorMode,
        companyId: companyId,
        profileId: user.id,
      );

      List<Map<String, dynamic>> trips = [];
      Map<String, Map<String, dynamic>> employees = {};
      if (widget.operatorMode) {
        employees = await supportService.fetchEmployeesMap(companyId);
      } else {
        trips = await supportService.fetchReportableTrips(employeeId!);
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

  void _subscribe(String profileId, String? companyId) {
    if (_channel != null) return;
    final filter = widget.operatorMode
        ? (companyId == null
              ? null
              : PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'company_id',
                  value: companyId,
                ))
        : PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'passenger_profile_id',
            value: profileId,
          );
    _channel = widget.client
        .channel(
          'support-cases-${widget.operatorMode ? (companyId ?? 'global') : profileId}',
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'support_cases',
          filter: filter,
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
    final l10n = AppLocalizations.of(context);
    if (isPassenger && supportCase['status'] == 'awaiting_response') {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.awaitingDriverResponse)));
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
    final l10n = AppLocalizations.of(context);
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: AppStatePanel(
            title: l10n.supportLoadErrorTitle,
            message: _error!,
            icon: Icons.support_agent_rounded,
            actionLabel: l10n.retry,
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
              label: Text(l10n.reportProblem),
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
                    l10n.noReportsYet,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    widget.operatorMode
                        ? l10n.noReportsOperatorBody
                        : l10n.noReportsPassengerBody,
                    textAlign: TextAlign.center,
                  ),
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
                  final resolved = status == 'resolved';
                  final subtitle = widget.operatorMode
                      ? '${name ?? 'Pasajero'} · ${_tripLabelFromCase(item)}'
                            '${resolved ? ' · ${l10n.statusResolved}' : ''}'
                      : resolved
                      ? l10n.statusResolved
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
      await SupportService(widget.client).createCase(
        companyId: widget.companyId,
        tripId: _tripId!,
        employeeId: widget.employeeId,
        profileId: widget.profileId,
        subject: _subject.text.trim(),
        description: _description.text.trim(),
      );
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
  final _scrollController = ScrollController();
  final Map<String, Future<String>> _imageUrls = {};
  List<Map<String, dynamic>> _messages = [];
  PlatformFile? _attachment;
  Uint8List? _attachmentBytes;
  bool _loading = true;
  bool _sending = false;
  bool _resolving = false;
  late String _status;
  RealtimeChannel? _channel;

  String get _caseId => widget.supportCase['id'] as String;
  bool get _isResolved => _status == 'resolved';

  @override
  void initState() {
    super.initState();
    _status = widget.supportCase['status'] as String? ?? 'awaiting_response';
    unawaited(_loadMessages());
    unawaited(_refreshStatus());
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
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'support_cases',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: _caseId,
          ),
          callback: (payload) {
            final status = payload.newRecord['status'] as String?;
            if (mounted && status != null) setState(() => _status = status);
          },
        )
        .subscribe();
  }

  Future<void> _refreshStatus() async {
    try {
      final status = await SupportService(widget.client)
          .fetchCaseStatus(_caseId);
      if (mounted && status != null && !_isResolved) {
        setState(() => _status = status);
      }
    } on PostgrestException {
      // The send and resolve operations still check the current server status.
    }
  }

  Future<void> _resolve() async {
    if (_resolving || _isResolved) return;
    final english = AppLocalizations.of(context).isEnglish;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          english ? 'Resolve this problem?' : '¿Resolver este problema?',
        ),
        content: Text(
          english
              ? 'The chat will be closed and no more messages can be sent.'
              : 'El chat quedará cerrado y no se podrán enviar más mensajes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(english ? 'Cancel' : 'Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(english ? 'Resolve' : 'Resolver'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _resolving = true);
    try {
      await SupportService(widget.client).resolveCase(_caseId);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on PostgrestException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  @override
  void dispose() {
    _message.dispose();
    _scrollController.dispose();
    final channel = _channel;
    if (channel != null) unawaited(widget.client.removeChannel(channel));
    super.dispose();
  }

  Future<void> _loadMessages({bool forceScroll = false}) async {
    try {
      final rows = await SupportService(widget.client).fetchMessages(_caseId);
      if (!mounted) return;
      final nearBottom =
          !_scrollController.hasClients ||
          _scrollController.position.maxScrollExtent -
                  _scrollController.position.pixels <
              120;
      final shouldScroll = _loading || forceScroll || nearBottom;
      setState(() {
        _messages = rows;
        _loading = false;
      });
      if (shouldScroll) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        });
      }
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
    if (_isResolved || _sending || (body.isEmpty && file == null)) return;
    setState(() => _sending = true);
    try {
      Uint8List? bytes;
      String? contentType;
      if (file != null) {
        bytes = _attachmentBytes;
        if (bytes == null) {
          throw const FormatException('No se pudo leer la imagen.');
        }
        contentType = _mimeType(file);
      }
      await SupportService(widget.client).sendMessage(
        caseId: _caseId,
        senderProfileId: widget.client.auth.currentUser!.id,
        body: body,
        attachmentBytes: bytes,
        attachmentName: file?.name,
        contentType: contentType,
      );
      if (!mounted) return;
      _message.clear();
      setState(() {
        _attachment = null;
        _attachmentBytes = null;
      });
      await _loadMessages(forceScroll: true);
    } on PostgrestException catch (error) {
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

  DateTime? _localTime(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  DateTime? _itemTime(int index) => _localTime(
    index == 0
        ? widget.supportCase['created_at']
        : _messages[index - 1]['created_at'],
  );

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dayLabel(DateTime date) {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final english = AppLocalizations.of(context).isEnglish;
    if (_sameDay(date, now)) return english ? 'Today' : 'Hoy';
    if (_sameDay(date, yesterday)) return english ? 'Yesterday' : 'Ayer';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year;
    return '$day/$month/$year';
  }

  String _timeLabel(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Widget _chatItem(int index, String? currentId) {
    final time = _itemTime(index);
    final previous = index == 0 ? null : _itemTime(index - 1);
    final showDay =
        time != null && (previous == null || !_sameDay(time, previous));
    final initial = index == 0;
    final item = initial ? null : _messages[index - 1];
    final mine = initial
        ? !widget.operatorMode
        : item!['sender_profile_id'] == currentId;
    final body = initial
        ? widget.supportCase['description'] as String? ?? ''
        : item!['body'] as String? ?? '';
    final path = item?['attachment_path'] as String?;
    final english = AppLocalizations.of(context).isEnglish;
    return Column(
      children: [
        if (showDay)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.raisedSurface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                child: Text(
                  _dayLabel(time),
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.mutedText),
                ),
              ),
            ),
          ),
        Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: _Bubble(
            mine: mine,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (initial) ...[
                  Text(
                    english ? 'Initial report' : 'Reporte inicial',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.mutedGold,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                if (path != null) ...[
                  _messageImage(path),
                  if (body.isNotEmpty) const SizedBox(height: 6),
                ],
                if (body.isNotEmpty) Text(body),
                if (time != null)
                  Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _timeLabel(time),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedText,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentId = widget.client.auth.currentUser?.id;
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.supportCase['subject'] as String? ??
              (l10n.isEnglish ? 'Report' : 'Reporte'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!_isResolved)
            TextButton.icon(
              onPressed: _resolving ? null : _resolve,
              icon: const Icon(Icons.check_circle_outline_rounded),
              label: Text(l10n.isEnglish ? 'Resolve' : 'Resolver'),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    itemCount: _messages.length + 1,
                    itemBuilder: (context, index) =>
                        _chatItem(index, currentId),
                  ),
          ),
          if (!_isResolved) ...[
            if (_attachmentBytes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        _attachmentBytes!,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_outlined),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _attachment!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.isEnglish
                          ? 'Remove image'
                          : 'Quitar imagen',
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
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: l10n.isEnglish
                          ? 'Attach image'
                          : 'Adjuntar imagen',
                      onPressed: _sending ? null : _pickImage,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _message,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: l10n.writeMessageHint,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                              color: AppColors.mutedGold,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: l10n.send,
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
          ] else
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppColors.green,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(child: Text(l10n.statusResolved)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _messageImage(String path) {
    final url = _imageUrls.putIfAbsent(
      path,
      () => SupportService(widget.client).signedImageUrl(path),
    );
    final english = AppLocalizations.of(context).isEnglish;
    return FutureBuilder<String>(
      future: url,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => setState(() => _imageUrls.remove(path)),
            child: Text(english ? 'Retry image' : 'Reintentar imagen'),
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 180,
            height: 120,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final imageUrl = snapshot.data!;
        return Semantics(
          button: true,
          label: english ? 'Open image' : 'Abrir imagen',
          child: GestureDetector(
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => _ChatImageViewer(url: imageUrl),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                imageUrl,
                width: 240,
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => SizedBox(
                  width: 180,
                  height: 90,
                  child: Center(
                    child: Text(
                      english ? 'Image unavailable' : 'Imagen no disponible',
                    ),
                  ),
                ),
              ),
            ),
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
    final maxWidth = (MediaQuery.sizeOf(context).width * 0.78)
        .clamp(160.0, 460.0)
        .toDouble();
    const radius = Radius.circular(16);
    const corner = Radius.circular(4);
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: mine ? const Color(0xFF302710) : AppColors.raisedSurface,
        border: Border.all(color: mine ? AppColors.bronze : AppColors.border),
        borderRadius: BorderRadius.only(
          topLeft: mine ? radius : corner,
          topRight: mine ? corner : radius,
          bottomLeft: radius,
          bottomRight: radius,
        ),
      ),
      child: child,
    );
  }
}

class _ChatImageViewer extends StatelessWidget {
  const _ChatImageViewer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final english = AppLocalizations.of(context).isEnglish;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(english ? 'Image' : 'Imagen'),
      ),
      body: SafeArea(
        child: Center(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Text(
                english ? 'Image unavailable' : 'Imagen no disponible',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
