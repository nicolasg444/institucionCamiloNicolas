# Instalación y publicación de la Suite Escolar (gratis)

## Arquitectura

| Parte | Dónde vive | Costo |
|---|---|---|
| **Front** (las páginas: carpeta `web/`) | Cloudflare Pages (recomendado) o Vercel | Gratis |
| **Back y base de datos** (datos, cuentas, seguridad) | Supabase | Gratis (plan Free) |

No hace falta un servidor propio: las páginas se sirven desde Cloudflare y hablan directamente con Supabase. Las cuentas, las contraseñas cifradas y los permisos viven en la base de datos.

---

## Paso 0. ¿Proyecto de Supabase nuevo? (si no, salte al paso 1)

Si va a usar un proyecto propio en lugar del que ya existe:
1. En https://supabase.com → **New organization** (nombre del colegio, plan **Free**) → **New project**.
   - Nombre: `suite-escolar`. Región: **East US (North Virginia)** u otra cercana a Colombia.
   - Guarde la contraseña de la base de datos en un lugar seguro (no se usa en la plataforma).
2. Cuando termine de crearse: **SQL Editor** → ejecute `supabase/00_esquema_base.sql` (crea todas las tablas).
3. En **Project Settings → API Keys** (o el botón **Connect**) copie:
   - la **Project URL** (`https://xxxx.supabase.co`)
   - la **Publishable key** (`sb_publishable_...`). **Nunca** use la *secret key* en la plataforma.
4. Péguelas en `web/config.js` en `SUPABASE_URL` y `SUPABASE_ANON_KEY`, y suba el cambio a GitHub.

Para **otro colegio**, antes de ejecutar los scripts busque y reemplace `tomas-carrasquilla-ied` por el identificador del colegio en los tres archivos SQL, y cambie nombre, sigla, lema, ciudad y `DEFAULT_COLEGIO_ID` en `web/config.js`.

## Paso 1. Base de datos (una sola vez, unos 5 minutos)

En https://supabase.com → su proyecto → **SQL Editor** → **New query**. Ejecute en este orden (copiar todo el archivo, pegar, **Run**):

1. `supabase/01_tablas_y_sincronizacion.sql`
   Crea las tablas que faltaban, alinea columnas y activa la sincronización entre módulos.
2. `supabase/02_cuentas_y_seguridad.sql`
   Activa las cuentas individuales y la seguridad por filas.
   Después: `supabase/03_nivelaciones.sql`.
   Nivelaciones: nota del plan de mejoramiento (30%) + sustentación (70%), conectadas con la planilla de Notas.

Los archivos se pueden ejecutar varias veces sin riesgo y no borran datos.

3. **Cuenta de rectoría.** En una consulta nueva ejecute, con los datos reales:
   ```sql
   select public.suite_crear_rector('tomas-carrasquilla-ied', '12345678', 'Nombre del Rector(a)');
   ```
   Aparece algo como `Código de activación para …: K7M42P`. Entréguele ese código al rector(a).

> Desde ese momento la plataforma deja sola la contraseña por perfil y pasa a cuentas individuales. No hay que cambiar nada en el código.

## Paso 2. Publicar las páginas

**Opción recomendada: Cloudflare Pages conectado a GitHub** (cada cambio que se sube a GitHub se publica solo)
1. https://dash.cloudflare.com → **Workers y Pages** → **Crear** → **Pages** → **Conectar con Git**.
2. Autorice GitHub y elija el repositorio de la plataforma.
3. Framework preset: **None** · Build command: *(vacío)* · Build output directory: **`web`**.
4. **Guardar e implementar**.

**Alternativa: Cloudflare Pages arrastrando la carpeta**
1. Cree una cuenta gratuita en https://dash.cloudflare.com.
2. **Workers y Pages** → **Crear** → **Pages** → **Subir recursos** (*Upload assets*).
3. Nombre del proyecto: `suite-ctc` (quedará `https://suite-ctc.pages.dev`).
4. Arrastre **la carpeta `web`** (solo esa) → **Implementar**.

**Alternativa: Vercel** (`web/vercel.json` ya trae la configuración)
```bash
npx vercel deploy web --prod
```
Su plan gratuito (Hobby) es solo para uso personal y no comercial. Para un colegio o un producto que se vende, use Cloudflare o un plan pago de Vercel.

Para **actualizar** la plataforma, vuelva a subir la carpeta `web`.

## Paso 3. Primer ingreso y carga de datos (rectoría)

1. El rector(a) abre la plataforma → **Personal del colegio** → **"¿Primera vez…? Use su código"** → documento, código y contraseña nueva.
2. **Directorio de estudiantes** → *Subir Excel SIMAT*. Con esto quedan creados los estudiantes **y los cursos**.
   (Para el curso 703 hay un archivo listo en `_privado/estudiantes_703_desde_observador.csv`).
3. **Usuarios y accesos → Personal** → *Descargar plantilla* → llenar con nombre, documento y perfil de cada docente → *Importar desde Excel*. La plataforma genera e imprime los códigos de activación.
4. **Notas → Carga académica**: qué docente dicta qué materia y en qué curso. Los docentes también pueden agregar sus materias desde **"Mis materias"**.
5. **Usuarios y accesos → Familias** → *Imprimir códigos* (por curso) y entréguelos en la matrícula o con el boletín.
6. **Analítica académica**: vuelva a subir el Excel consolidado de notas.
7. **Horarios** → *Importar desde la plataforma* → ajustar → *Guardar y publicar*.

---

## Límites del plan gratuito de Supabase

- **Pausa por inactividad:** si nadie usa la plataforma durante una semana (por ejemplo, en vacaciones), Supabase la pausa y avisa por correo. Se reactiva en el panel con **Restore project** y conserva todos los datos.
- **Espacio:** 500 MB de base de datos, suficiente para varios años de un colegio.
- **Copias de seguridad:** el plan gratuito no incluye copias descargables. Exporte periódicamente el Directorio y las notas a Excel desde los módulos.
- **Recomendación si se vende como servicio:** plan Pro de Supabase (alrededor de US$25/mes, verifique en https://supabase.com/pricing). No se pausa y tiene copias diarias.
