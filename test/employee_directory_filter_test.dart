import 'package:flutter_test/flutter_test.dart';

import 'package:transporte/utils/employee_directory_filter.dart';

void main() {
  final companies = [
    {'id': 'company-a', 'name': 'Empresa Norte'},
    {'id': 'company-b', 'name': 'Empresa Sur'},
  ];
  final employees = [
    {
      'id': 'employee-a',
      'company_id': 'company-a',
      'employee_number': 'A-101',
      'full_name': 'Ana Pérez',
      'is_active': true,
    },
    {
      'id': 'employee-b',
      'company_id': 'company-b',
      'employee_number': 'B-202',
      'full_name': 'Luis Gómez',
      'is_active': false,
    },
  ];

  test('searches by employee code, name, and company', () {
    expect(
      filterEmployees(
        employees: employees,
        companies: companies,
        searchTerm: 'a-101',
      ).map((employee) => employee['id']),
      ['employee-a'],
    );
    expect(
      filterEmployees(
        employees: employees,
        companies: companies,
        searchTerm: 'luis',
      ).map((employee) => employee['id']),
      ['employee-b'],
    );
    expect(
      filterEmployees(
        employees: employees,
        companies: companies,
        searchTerm: 'empresa sur',
      ).map((employee) => employee['id']),
      ['employee-b'],
    );
  });

  test('combines company and active-state filters', () {
    expect(
      filterEmployees(
        employees: employees,
        companies: companies,
        companyId: 'company-b',
        status: 'active',
      ),
      isEmpty,
    );
    expect(
      filterEmployees(
        employees: employees,
        companies: companies,
        companyId: 'company-b',
        status: 'inactive',
      ).map((employee) => employee['id']),
      ['employee-b'],
    );
  });
}
