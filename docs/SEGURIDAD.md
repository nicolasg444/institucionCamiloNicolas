# Seguridad de la plataforma

## Cómo funciona con las cuentas instaladas

- **Cada persona tiene su cuenta** (documento + contraseña). Las contraseñas se guardan cifradas con bcrypt; nadie, ni siquiera rectoría, puede verlas.
- **La base de datos decide qué ve cada quien** (seguridad por filas, RLS). Cada petición lleva un token de sesión de 12 horas; la base de datos lo verifica antes de responder.

| Quién | Qué puede ver o hacer |
|---|---|
| Visitante sin sesión | Nada, salvo enviar la encuesta de caracterización y presentar evaluaciones con código |
| Personal del colegio | Toda la información de la institución |
| Rectoría / coordinación | Además: crear y desactivar cuentas, generar códigos |
| Familia | Solo a **sus** hijos: notas, asistencia, PIAR, observador, cartera y mensajes; además el calendario y los comunicados |
| Cuenta desactivada | Pierde el acceso de inmediato |

- **Protección contra intentos:** 5 contraseñas equivocadas bloquean la cuenta 15 minutos; 8 códigos de estudiante equivocados bloquean ese código 30 minutos.
- **Códigos de activación:** de un solo uso para el personal, con vencimiento de 30 días.
- **Salir** invalida la sesión en la base de datos, no solo en el navegador.

Estas reglas se probaron en PostgreSQL 18 (más de 45 comprobaciones) y con un recorrido completo en el navegador de los tres tipos de cuenta.

## Antes de la instalación (modo de contraseña por perfil)

Mientras no se ejecute `02_cuentas_y_seguridad.sql`, el control de acceso ocurre en el navegador y la base de datos responde a cualquiera que tenga la dirección del proyecto. Úselo solo para pruebas internas. **No lo use con datos reales de toda la comunidad sin instalar las cuentas.**

## Lo que se corrigió en la revisión

- Se eliminaron los 15 inicios de sesión propios de los módulos y los PIN visibles en pantalla.
- Se retiraron del código una contraseña personal, la clave maestra del PIAR y la de administrador de evaluaciones.
- Se retiraron del sitio los datos reales de estudiantes y de docentes que estaban incrustados en el código (quedaron en `_privado/`).
- Se corrigieron vulnerabilidades de inyección de código (XSS) en Mensajes, Directorio y Notas.
- Se retiró la simulación de pagos con tarjeta ("Wompi").

## Deshacer

Al final de `02_cuentas_y_seguridad.sql` hay una sección **REVERTIR**, que vuelve a la contraseña por perfil.

## Datos personales (Ley 1581 de 2012)

La plataforma trata datos de menores de edad. El colegio debe contar con la autorización de los acudientes, que normalmente se firma en la matrícula. Si la plataforma la presta un tercero, debe firmarse un contrato de transmisión de datos.
