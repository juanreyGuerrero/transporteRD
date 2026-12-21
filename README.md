# TransporteRD

Aplicacion Flutter para solicitar traslados empresariales con Supabase.

## Flujo disponible

- Inicio de sesion con correo y contrasena de una cuenta invitada.
- Lectura del perfil, rutas asignadas y empleados activos del usuario.
- Registro de solicitudes con ruta, tipo de traslado, fecha y hora, turno y empleado opcional.
- La base de datos valida permisos, empresa, ruta y hora limite mediante RLS y triggers.

## Preparar los datos iniciales

Antes de iniciar sesion, el backend debe tener:

1. Una empresa activa.
2. Un usuario invitado en Supabase Auth y un perfil activo asociado a esa empresa.
3. Al menos una ruta activa asignada a la empresa mediante `company_routes`.
4. Empleados activos, si se desea asociar una solicitud a un empleado.

El proyecto aun no incluye una pantalla para crear la empresa, invitar usuarios ni asignar rutas. Si el perfil no existe o no tiene rutas asignadas, la aplicacion muestra ese estado y no permite enviar solicitudes.

La URL de Supabase y la publishable key se configuran en `lib/main.dart`. No incluir una `service_role` key en la aplicacion.

## Desarrollo

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Las migraciones SQL estan en `supabase/migrations/`.
