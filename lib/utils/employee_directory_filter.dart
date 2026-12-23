List<Map<String, dynamic>> filterEmployees({
  required List<Map<String, dynamic>> employees,
  required List<Map<String, dynamic>> companies,
  String searchTerm = '',
  String? companyId,
  String? status,
}) {
  final search = searchTerm.trim().toLowerCase();
  return employees.where((employee) {
    final employeeCompanyId = employee['company_id'] as String;
    final isActive = employee['is_active'] == true;
    if (companyId != null && employeeCompanyId != companyId) return false;
    if (status == 'active' && !isActive) return false;
    if (status == 'inactive' && isActive) return false;
    if (search.isEmpty) return true;

    final company = companies.where((item) => item['id'] == employeeCompanyId);
    final companyName = company.isEmpty ? '' : company.first['name'] as String;
    final searchable = [
      employee['employee_number'],
      employee['identification_number'],
      employee['phone'],
      employee['email'],
      employee['full_name'],
      companyName,
    ].join(' ').toLowerCase();
    return searchable.contains(search);
  }).toList();
}
