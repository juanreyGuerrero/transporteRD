import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CompanyDialog extends StatefulWidget {
  const CompanyDialog({super.key, required this.company, required this.onSave});

  final Map<String, dynamic>? company;
  final Future<void> Function(String name, String cutoff, bool isActive) onSave;

  @override
  State<CompanyDialog> createState() => _CompanyDialogState();
}

class _CompanyDialogState extends State<CompanyDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _cutoffController;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.company?['name'] as String? ?? '',
    );
    final cutoff = widget.company?['request_cutoff_time'] as String?;
    _cutoffController = TextEditingController(
      text: cutoff == null ? '18:00' : cutoff.substring(0, 5),
    );
    _isActive = widget.company?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _cutoffController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _nameController.text.trim(),
        _cutoffController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.company == null ? 'Nueva empresa' : 'Editar empresa'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nombre'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Campo requerido'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cutoffController,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: 'Hora límite',
                hintText: '18:00',
              ),
              validator: (value) =>
                  value != null &&
                      RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value)
                  ? null
                  : 'Usa el formato HH:MM',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Empresa activa'),
              value: _isActive,
              onChanged: (value) => setState(() => _isActive = value),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }
}

class RouteDialog extends StatefulWidget {
  const RouteDialog({super.key, required this.route, required this.onSave});

  final Map<String, dynamic>? route;
  final Future<void> Function(
    String name,
    String origin,
    String destination,
    bool isActive,
  )
  onSave;

  @override
  State<RouteDialog> createState() => _RouteDialogState();
}

class _RouteDialogState extends State<RouteDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _originController;
  late final TextEditingController _destinationController;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.route?['name'] as String? ?? '',
    );
    _originController = TextEditingController(
      text: widget.route?['origin'] as String? ?? '',
    );
    _destinationController = TextEditingController(
      text: widget.route?['destination'] as String? ?? '',
    );
    _isActive = widget.route?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _nameController.text.trim(),
        _originController.text.trim(),
        _destinationController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.route == null ? 'Nueva ruta' : 'Editar ruta'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _requiredField(_nameController, 'Nombre'),
              const SizedBox(height: 12),
              _requiredField(_originController, 'Origen'),
              const SizedBox(height: 12),
              _requiredField(_destinationController, 'Destino'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ruta activa'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }

  Widget _requiredField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'Campo requerido' : null,
    );
  }
}

class UserDialog extends StatefulWidget {
  const UserDialog({
    super.key,
    required this.user,
    required this.companies,
    required this.employees,
    required this.onSave,
  });

  final Map<String, dynamic>? user;
  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> employees;
  final Future<void> Function(
    String email,
    String fullName,
    String companyId,
    String role,
    String? employeeId,
    bool isActive,
  )
  onSave;

  @override
  State<UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<UserDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  late final TextEditingController _nameController;
  String? _companyId;
  String? _employeeId;
  String _role = 'operator';
  bool _isActive = true;
  bool _isSaving = false;
  String? _error;

  Map<String, dynamic>? get _profile {
    final value = widget.user?['profile'];
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(
      text: widget.user?['email'] as String? ?? '',
    );
    _nameController = TextEditingController(
      text: _profile?['full_name'] as String? ?? '',
    );
    final profileCompanyId = _profile?['company_id'] as String?;
    if (profileCompanyId != null) {
      _companyId =
          widget.companies.any((company) => company['id'] == profileCompanyId)
          ? profileCompanyId
          : null;
    } else {
      _companyId = widget.companies.isEmpty
          ? null
          : widget.companies.first['id'] as String;
    }
    final role = _profile?['role'] as String?;
    if (role == 'operator' || role == 'admin' || role == 'employee') {
      _role = role!;
    }
    _employeeId = _profile?['employee_id'] as String?;
    _isActive = _profile?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() ||
        _companyId == null ||
        widget.companies.isEmpty ||
        (_role == 'employee' && _employeeId == null)) {
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _emailController.text.trim(),
        _nameController.text.trim(),
        _companyId!,
        _role,
        _role == 'employee' ? _employeeId : null,
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on FunctionException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInvite = widget.user == null;
    final currentCompanyId = _profile?['company_id'] as String?;
    final currentCompanyUnavailable =
        currentCompanyId != null &&
        !widget.companies.any((company) => company['id'] == currentCompanyId);
    final availableEmployees = widget.employees
        .where(
          (employee) =>
              employee['company_id'] == _companyId &&
              employee['is_active'] == true,
        )
        .toList();
    return AlertDialog(
      title: Text(isInvite ? 'Invitar usuario' : 'Perfil de usuario'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isInvite)
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo'),
                  validator: (value) =>
                      value != null &&
                          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(value.trim())
                      ? null
                      : 'Escribe un correo válido',
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_emailController.text),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Nombre completo'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Campo requerido'
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _companyId,
                decoration: const InputDecoration(labelText: 'Empresa'),
                items: widget.companies
                    .map(
                      (company) => DropdownMenuItem(
                        value: company['id'] as String,
                        child: Text(company['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: widget.companies.isEmpty
                    ? null
                    : (value) => setState(() {
                        _companyId = value;
                        if (!_isEmployeeAvailable(value, _employeeId)) {
                          _employeeId = null;
                        }
                      }),
                validator: (value) =>
                    value == null ? 'Selecciona una empresa activa' : null,
              ),
              if (currentCompanyUnavailable)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'La empresa actual no está activa. Selecciona una empresa activa.',
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Rol'),
                items: const [
                  DropdownMenuItem(value: 'operator', child: Text('Operador')),
                  DropdownMenuItem(
                    value: 'admin',
                    child: Text('Administrador'),
                  ),
                  DropdownMenuItem(value: 'employee', child: Text('Pasajero')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _role = value;
                      if (value != 'employee') _employeeId = null;
                    });
                  }
                },
              ),
              if (_role == 'employee') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue:
                      availableEmployees.any(
                        (employee) => employee['id'] == _employeeId,
                      )
                      ? _employeeId
                      : null,
                  decoration: const InputDecoration(labelText: 'Pasajero'),
                  items: availableEmployees
                      .map(
                        (employee) => DropdownMenuItem(
                          value: employee['id'] as String,
                          child: Text(
                            '${employee['full_name']} · '
                            '${employee['employee_number']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: availableEmployees.isEmpty
                      ? null
                      : (value) => setState(() => _employeeId = value),
                  validator: (value) =>
                      value == null ? 'Selecciona un pasajero activo' : null,
                ),
                if (availableEmployees.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('No hay pasajeros activos en esta empresa.'),
                  ),
              ],
              if (!isInvite)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Perfil activo'),
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                ),
              if (widget.companies.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Crea una empresa activa antes de invitar usuarios.',
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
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
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving || widget.companies.isEmpty ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isInvite ? 'Enviar invitación' : 'Guardar'),
        ),
      ],
    );
  }

  bool _isEmployeeAvailable(String? companyId, String? employeeId) {
    if (companyId == null || employeeId == null) return false;
    return widget.employees.any(
      (employee) =>
          employee['id'] == employeeId &&
          employee['company_id'] == companyId &&
          employee['is_active'] == true,
    );
  }
}

class EmployeeDialog extends StatefulWidget {
  const EmployeeDialog({
    super.key,
    required this.employee,
    required this.companies,
    required this.canChangeCompany,
    required this.canChangeEmail,
    required this.onSave,
  });

  final Map<String, dynamic>? employee;
  final List<Map<String, dynamic>> companies;
  final bool canChangeCompany;
  final bool canChangeEmail;
  final Future<void> Function(
    String companyId,
    String employeeNumber,
    String identificationNumber,
    String phone,
    String email,
    String fullName,
    bool isActive,
  )
  onSave;

  @override
  State<EmployeeDialog> createState() => _EmployeeDialogState();
}

class _EmployeeDialogState extends State<EmployeeDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _numberController;
  late final TextEditingController _identificationController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  late final TextEditingController _nameController;
  String? _companyId;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _numberController = TextEditingController(
      text: widget.employee?['employee_number'] as String? ?? '',
    );
    _identificationController = TextEditingController(
      text: widget.employee?['identification_number'] as String? ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.employee?['phone'] as String? ?? '',
    );
    _emailController = TextEditingController(
      text: widget.employee?['email'] as String? ?? '',
    );
    _nameController = TextEditingController(
      text: widget.employee?['full_name'] as String? ?? '',
    );
    final existingCompanyId = widget.employee?['company_id'] as String?;
    if (existingCompanyId != null &&
        widget.companies.any((company) => company['id'] == existingCompanyId)) {
      _companyId = existingCompanyId;
    } else {
      final activeCompanies = widget.companies.where(
        (company) => company['is_active'] == true,
      );
      _companyId = activeCompanies.isEmpty
          ? null
          : activeCompanies.first['id'] as String;
    }
    _isActive = widget.employee?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _numberController.dispose();
    _identificationController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _companyId == null) return;
    final number = _numberController.text.trim();
    final identification = _identificationController.text.trim();
    if (number.isEmpty && identification.isEmpty) {
      setState(
        () => _error = 'Escribe el número de empleado o la identificación.',
      );
      return;
    }
    final email = _emailController.text.trim();
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _error = 'Escribe un correo electrónico válido.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _companyId!,
        number.isEmpty ? identification : number,
        identification,
        _phoneController.text.trim(),
        email,
        _nameController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.code == '23505'
              ? 'Ya existe un pasajero activo con ese código en esta empresa.'
              : error.code == '23503'
              ? 'No se puede cambiar la empresa de un pasajero con cuenta vinculada.'
              : error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentCompanyId = widget.employee?['company_id'] as String?;
    final availableCompanies = widget.companies.where(
      (company) =>
          company['is_active'] == true || company['id'] == currentCompanyId,
    );
    return AlertDialog(
      title: Text(
        widget.employee == null ? 'Nuevo pasajero' : 'Editar pasajero',
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _companyId,
                decoration: const InputDecoration(labelText: 'Empresa'),
                items: availableCompanies
                    .map(
                      (company) => DropdownMenuItem(
                        value: company['id'] as String,
                        child: Text(company['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: widget.canChangeCompany
                    ? (value) => setState(() => _companyId = value)
                    : null,
                validator: (value) =>
                    value == null ? 'Selecciona una empresa activa.' : null,
              ),
              if (!widget.canChangeCompany)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'La empresa no se puede cambiar mientras el pasajero tenga una cuenta vinculada.',
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _numberController,
                decoration: const InputDecoration(
                  labelText: 'Número de empleado o código',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _identificationController,
                decoration: const InputDecoration(
                  labelText: 'Número de identificación',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Teléfono'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailController,
                readOnly: !widget.canChangeEmail,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico para la invitación',
                  helperText:
                      'Si agregas un correo, enviaremos una invitación.',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Nombre completo'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Escribe el nombre del pasajero.'
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pasajero activo'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              const Text(
                'Al desactivar, se conserva el historial de traslados.',
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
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
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving || widget.companies.isEmpty ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }
}
