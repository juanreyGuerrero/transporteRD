# TransporteRD

Aplicacion Flutter para solicitar traslados empresariales con Supabase.

## Flujo disponible

- Supabase Auth gestiona el inicio de sesion con correo y contrasena.
- Los perfiles de empresa usan los roles `employee`, `operator` y `admin`.
- `global_admin` es un rol separado, sin empresa, para crear empresas.
- Los empleados activos registran traslados para si mismos y RLS limita su lectura a su propio historial.
- Operadores y administradores pueden consultar los traslados de su empresa; `void_trip` permite anularlos con un motivo.
- El catalogo de rutas es compartido entre empresas; los administradores de empresa y `global_admin` pueden mantenerlo.
- RLS y triggers validan empresa, empleado, ruta y permisos. `void_trip` realiza anulaciones auditadas.

## Preparar los datos iniciales

Antes de iniciar sesion, el backend debe tener:

1. Una empresa activa.
2. Un usuario invitado en Supabase Auth y un perfil activo asociado a esa empresa.
3. Rutas activas en el catalogo compartido.
4. Empleados activos con un perfil `employee` vinculado para que puedan iniciar sesion.

Para habilitar el panel global, aplica las migraciones y despliega la funcion `admin-users`:

```bash
supabase db push
supabase functions deploy admin-users
```

La funcion usa los secretos de Supabase en el servidor. Admite invitaciones y cambios de perfil dentro de la empresa para administradores, y gestion global para `global_admin`. Para invitar un empleado, se debe proporcionar su `employee_id` activo. No copies una `service_role` key a Flutter ni al repositorio.

El primer administrador global debe existir en Supabase Auth y recibir un perfil `global_admin` con `company_id` en `null`. Esto se configura una vez desde el SQL Editor de Supabase; las invitaciones posteriores se gestionan desde el panel de la app. El rol global no se puede asignar desde la interfaz.

El panel global permite crear/activar empresas, invitar usuarios y administrar perfiles no globales. Las rutas no se asignan por empresa: el catalogo es compartido. Los administradores de empresa tambien pueden gestionar perfiles y rutas mediante la funcion/API autorizada.

La migracion `20261221220000_add_employee_role.sql` agrega el rol de empleado. La migracion `20261221220100_employee_self_service_trips.sql` renombra `transport_requests` a `trips` y cambia sus permisos. El formulario Flutter de empleado ya usa `trips`; las pantallas de historial, anulacion, filtros y exportacion CSV todavia deben integrarse en Flutter. No apliques las migraciones a un proyecto remoto hasta revisar esas pantallas y validar el cambio con los datos del proyecto.

La URL de Supabase y la publishable key se configuran en `lib/main.dart`. No incluir una `service_role` key en la aplicacion.

## Desarrollo

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Las migraciones SQL estan en `supabase/migrations/`.
