# TransporteRD

Aplicacion Flutter para solicitar traslados empresariales con Supabase.

## Flujo disponible

- Supabase Auth gestiona el inicio de sesion con correo y contrasena.
- Los enlaces de invitacion y recuperacion abren el formulario para crear una contrasena antes de entrar a la app.
- Los perfiles de empresa usan los roles `employee`, `operator` y `admin`.
- `global_admin` es un rol separado, sin empresa, para crear empresas.
- El panel global muestra los traslados registrados hoy, las empresas activas y el último traslado; el acceso global a traslados está limitado por RLS a `global_admin`.
- Los pasajeros activos registran traslados para si mismos y RLS limita su lectura a su propio historial.
- Global admins y administradores de empresa pueden mantener el directorio de pasajeros dentro de su alcance; los códigos activos son únicos por empresa y desactivar no borra traslados.
- Administradores pueden crear pasajeros manualmente o importar una plantilla `.xlsx` con nombre, código de empleado, identificación, teléfono y correo. La importación revisa duplicados y muestra errores antes de guardar.
- Al guardar un pasajero con correo, el panel puede enviar una invitación de acceso. El backend comprueba que el correo invitado coincide con el correo asociado al pasajero.
- Cada pasajero tiene un QR ligado a su empresa, que operadores y administradores pueden escanear para registrar el check-in.
- El backend rechaza traslados si el pasajero no está activo o no pertenece a la empresa seleccionada.
- Operadores y administradores pueden consultar el historial de su empresa, filtrar traslados y exportar el resultado a CSV.
- Operadores y administradores pueden anular traslados de su empresa con un motivo obligatorio; `void_trip` guarda la auditoria.
- El catalogo de rutas es compartido entre empresas; los administradores de empresa y `global_admin` pueden mantenerlo.
- RLS y triggers validan empresa, empleado, ruta y permisos. `void_trip` realiza anulaciones auditadas.

## Preparar los datos iniciales

Antes de iniciar sesion, el backend debe tener:

1. Una empresa activa.
2. Un usuario invitado en Supabase Auth y un perfil activo asociado a esa empresa.
3. Rutas activas en el catalogo compartido.
4. Pasajeros activos con un perfil `employee` vinculado para que puedan iniciar sesion.

Para habilitar el panel global, aplica las migraciones y despliega la funcion `admin-users`:

```bash
supabase db push
supabase functions deploy admin-users
```

La funcion usa los secretos de Supabase en el servidor. Admite invitaciones y cambios de perfil dentro de la empresa para administradores, y gestion global para `global_admin`. Para invitar un pasajero, se debe proporcionar su `employee_id` activo y el correo debe coincidir con el registrado en su ficha. No copies una `service_role` key a Flutter ni al repositorio.

El primer administrador global debe existir en Supabase Auth y recibir un perfil `global_admin` con `company_id` en `null`. Esto se configura una vez desde el SQL Editor de Supabase; las invitaciones posteriores se gestionan desde el panel de la app. El rol global no se puede asignar desde la interfaz.

El panel global permite crear/activar empresas, invitar usuarios y administrar perfiles no globales. Las rutas no se asignan por empresa: el catalogo es compartido. Los administradores de empresa tambien pueden gestionar perfiles y rutas mediante la funcion/API autorizada.

Las migraciones `20261222025304_add_employee_role.sql`, `20261222025336_employee_self_service_trips.sql`, `20261222025526_restrict_helper_function_execution.sql` y `20261223090000_passenger_contact_and_invites.sql` agregan el rol empleado, convierten `transport_requests` en `trips`, configuran RLS, limitan la ejecucion de funciones auxiliares y agregan datos de contacto/estado de invitacion a pasajeros. El formulario de pasajeros y el panel de historial de operadores/administradores usan `trips`.

La URL de Supabase y la publishable key se configuran en `lib/main.dart`. No incluir una `service_role` key en la aplicacion.

## Desarrollo

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Las migraciones SQL estan en `supabase/migrations/`.
