# Suite Escolar 2026 · Colegio Tomás Carrasquilla I.E.D.

Plataforma institucional con 18 módulos conectados a una sola base de datos y un único inicio de sesión.

## Carpetas

| Carpeta | Contenido | ¿Se publica? |
|---|---|---|
| `web/` | El sitio completo (portal + 18 módulos) | **Sí, solo esta** |
| `supabase/` | Scripts SQL de la base de datos | No (se ejecutan en Supabase) |
| `docs/` | Despliegue, contraseñas y seguridad | No |
| `_privado/` | Datos reales retirados del código, listos para importar | **Nunca** |
| `scripts/` | `generar-clave.mjs` (cambiar contraseñas) y el registro de la migración | No |
| `_respaldo_original_2026-12-06/` | Copia exacta de los archivos antes de los cambios | No |

## Empezar

1. `docs/DESPLIEGUE.md`: instalación de la base de datos, cuentas, publicación gratuita y carga de datos.
2. `docs/CREDENCIALES.md`: contraseñas por perfil (confidencial).
3. `docs/SEGURIDAD.md`: cómo protege la plataforma los datos y qué se corrigió.
4. `docs/GUIA_RAPIDA.md`: guía para entregar a rectoría, docentes y familias.

## Cómo se conectan los módulos

```
                 Directorio de estudiantes (core_estudiantes)
                                  │
   ┌──────────┬──────────┬────────┼─────────┬───────────┬──────────┐
 Notas    Asistencia  Observador  PIAR   Convivencia  Cartera  Familias
   │          │           │         │                    │
 Comisiones   │      Alertas SAT ◄── notas + observador
 Analítica    └──► Excusas
 Menciones
```

- El **Directorio** es la única fuente de estudiantes. Los demás módulos lo leen y no mantienen listas propias.
- **Notas → carga académica** define qué docentes hay; Horarios y el inicio de sesión toman de ahí los nombres.
- La configuración institucional (nombre, año lectivo, periodos, escala SIEE) está en `web/config.js` y la usan todos los módulos.
- La base de datos se sincroniza sola: al abrir un PIAR se marca en el directorio; si cambia el nombre o el curso de un estudiante, se actualiza en Cartera; las columnas duplicadas se mantienen iguales.

## Probar en el computador

```bash
cd web
python -m http.server 8080
```
Abrir http://localhost:8080
