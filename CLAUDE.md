# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview
Flutter app for managing employee sanctions ("sanciones") at INSEVIG. Dual-architecture: online-only on web, offline-capable on mobile, with Supabase as the backend. UI text, comments, and commit messages are in Spanish; keep that convention.

`AGENTS.md` is a condensed mirror of this file — update both together when architecture facts change.

## Commands

```bash
flutter pub get                      # install deps
flutter run -d chrome                # web (online-only path)
flutter run -d android               # mobile (offline path)
flutter analyze                      # static analysis (CI adds --fatal-infos, non-blocking)
flutter test                         # see Testing note below
flutter build web --release --base-href "/sistema_sanciones_insevig/"   # base-href MUST match repo name for GitHub Pages
flutter build apk
```

- No code generation step. Hive adapters are **hand-written** (see Offline System); `build_runner`/`hive_generator` were removed from `dev_dependencies` (2026-09-19) since nothing in the repo used them (`grep -r "part '.*\.g\.dart'" lib/` was empty). Do not re-add them without an actual codegen need.
- CI pins Flutter `3.35.7` (bumped 2026-12-18 from `3.32.5`: that version predates `DropdownButtonFormField`/`Switch`'s `initialValue` parameter, added after v3.33.0-1.0.pre and first stable in 3.35.0 — the earlier pin would have failed to compile the deprecated-API migration done this session). Local `flutter analyze` currently reports issues; the CI analyze step is `continue-on-error`.
- `compileSdk 36` / AGP `8.9.1` (both bumped alongside the Flutter pin — transitive deps like `androidx.core:core` now require AGP ≥8.9.1/compileSdk ≥36 regardless of Flutter version). Gradle wrapper stays `8.12` — AGP 8.9.1 doesn't need a newer one. `permission_handler` pinned to `^12.0.1`, not `^13.0.2`: 13.x's native Android module (`permission_handler_android-14.1.0`) needs `compileSdk 37`, which isn't installable in this dev environment, and its `build.gradle.kts` also fails to compile against this project's Kotlin Gradle Plugin resolution at the older AGP — needs revisiting together if either is bumped again.

## Configuration & Secrets
- Supabase URLs and anon keys are **hardcoded as `const` strings** in `lib/core/config/supabase_config.dart` — there is no `.env`. To point at different Supabase projects, edit that file.
- `Supabase.initialize(debug: true)` and `print()` logging with emoji prefixes are used throughout. This is intentional; match the style when adding logs.

## Architecture

### Dual architecture (always branch on `kIsWeb`)
- **Web**: online-only. No Hive, no `OfflineManager`. Screens/repos call Supabase directly.
- **Mobile**: Hive local cache + sync queue; `OfflineManager` coordinates. Falls back to cached data when offline and replays queued writes on reconnect.

### Initialization (`lib/main.dart`)
1. `SupabaseConfig.initialize()` — brings up **two** Supabase clients.
2. Mobile only: `Hive.initFlutter()`, then `OfflineManager.instance.initialize()`, then pre-cache all active employees.
3. `MyApp` → `AuthWrapper` chooses `SplashScreen` / `LoginScreen` / `HomeScreen` from `AuthProvider` state.

### Dual Supabase clients (`lib/core/config/supabase_config.dart`)
- `SupabaseConfig.empleadosClient` → `empleados-insevig` project. Read-only `empleados` master table.
- `SupabaseConfig.sancionesClient` (a.k.a. `.client`, and `.auth`) → `sistema-sanciones-insevig` project. Auth + `sanciones` + `profiles`.
- Only the sanciones project is passed to `Supabase.initialize`; the employees client is a bare `SupabaseClient`.

### State management
- Provider. Only `AuthProvider` (`lib/core/providers/`) is registered at the root. Screens otherwise hold their own state and call services/repositories directly.
- `AuthProvider` validates that the auth `userId` is a well-formed UUID (regex) before querying `profiles`, and exposes role getters (`isSupervisor`, `isGerencia`, `isRrhh`, `isAprobador`, `isAdmin`, `isCoordinador`) that all treat `admin` as a superset.

### Screen size and per-screen subfolders (`lib/ui/screens/<screen_name>/`)
The 5 screens that grew past ~1200 lines (`historial_sanciones_screen.dart`, `home_screen.dart`, `detalle_sancion_screen.dart`, `edit_sancion_screen.dart`, `create_sancion_screen.dart`) were split (2026-09) by extracting self-contained chunks — PDF generation, approval dialogs, diagnostics, image/signature capture — into top-level functions under a matching subfolder (e.g. `lib/ui/screens/historial_sanciones/pdf_reportes.dart`). Extracted functions take `BuildContext` and any needed data/callbacks explicitly instead of closing over `State`; use `context.mounted` (not `State.mounted`) for post-await guards. Logic genuinely shared by more than one screen (image picking, signature pad) lives in `lib/ui/widgets/` instead (`foto_evidencia_picker.dart`, `firma_section.dart`, used by both `create_` and `edit_sancion_screen.dart`). Follow this pattern for new screens that grow large — don't let a screen File regrow past ~1200 lines without splitting it the same way.

### Offline System (mobile only, `lib/core/offline/`)
- **`OfflineDatabase`**: 4 Hive boxes — `empleados_offline`, `sanciones_offline`, `sync_queue`, `metadata`.
- **Hive adapters are hand-written** in `offline_database.dart`: `EmpleadoModelAdapter` (`typeId = 0`) and `SancionModelAdapter` (`typeId = 1`). Both serialize via the model's `toMap()` / `fromMap()` as a Hive map — so adding a model field needs no adapter change, just `toMap`/`fromMap`.
- **`OfflineManager`**: connectivity listener triggers `_processSyncQueue()`. Queued op types: `create_sancion`, `update_sancion`, `aprobar_gerencia`, `revision_rrhh`, `change_status`, `toggle_pendiente`, `delete_sancion` — each has a dedicated `_syncXxx` handler that calls the matching `SancionService` method and **must `throw`/`rethrow` on any failure** (including a `false` return from a service method), since `_processSyncQueue()` only removes a queue item once its handler succeeds; a handler that swallows an error causes silent data loss. Failed items are retried (with an attempt counter) up to `_maxSyncAttempts` before being dropped. Employee sync (`_syncEmpleados`) is a full refetch — incremental sync is a TODO.
- **Repositories** (`EmpleadoRepository`, `SancionRepository`): the abstraction screens should use; each decides online-direct vs. cache+queue based on connectivity.
- **`ConnectivityService`**: wraps `connectivity_plus`.

## Data Model

### `empleados` (empleados-insevig, read-only)
Keyed by **integer `cod`**, not UUID. Columns include `cod`, `es_activo`, `es_liquidado`, `es_suspendido`, `nomdep` (department), `nomcargo` (position). Cached into Hive on mobile at startup.

### `profiles` (sistema-sanciones-insevig)
`id` (UUID PK, FK → `auth.users`), `email`, `full_name`, `role`, `department`, `is_active`. Standard Supabase Auth integration — **not** a table called `usuarios`. On sign-up, `AuthProvider.signUp` inserts the profile row with retry (up to 5 attempts) because `auth.uid()` lags briefly after user creation.

### `sanciones` (sistema-sanciones-insevig)
`supervisor_id` (FK → `profiles.id`). `SancionService` reads with the supervisor name joined: `*, profiles!sanciones_supervisor_id_fkey(full_name)`.

Key `SancionModel` fields: `status`, `pendiente` (bool), `comentariosGerencia`, `comentariosRrhh`, `fechaRevision`, `reviewedBy`, `horasExtras` (only for `tipoSancion == 'HORAS EXTRAS'`). `id` self-generates a UUID v4 if not supplied.

**Pagination**: PostgREST caps every request at 1000 rows. With 3000+ sanciones this silently dropped older records from the Historial view. All list reads in `SancionService` go through the `_fetchAllPaged()` helper (paginates with `.range()` until a short page). Any new `sanciones` list query must use it — plain `.select().order()` will truncate.

### Sanction status lifecycle
`borrador` → `enviado` → `aprobado` | `rechazado`
- Gerencia acts on `enviado` (`canBeApprovedByGerencia`).
- RRHH reviews after `aprobado` once `comentariosGerencia` is set (`canBeReviewedByRrhh`); RRHH can move it to `rechazado`.
- `pendiente` is recomputed whenever `status` changes.
- A discount code is **encoded inside `comentariosGerencia`** as `"D10% - free-text comment"`; `codigoDescuento` / `comentarioSinCodigo` getters parse it.

### Roles & permissions
Roles seen in code: `supervisor`, `coordinador`, `gerencia`, `rrhh`, `aprobador`, `admin` (CLAUDE's earlier list omitted `coordinador`; `hasPermission('supervisor')` accepts it). `UserModel.canCreateSanciones` / `canApprove` / `canViewAllSanciones` are the source of truth — route permission checks through `AuthProvider.hasPermission` or those getters, not string comparisons.

## Módulo "Cambios de Puesto" (`lib/features/cambios_puesto/`)
Unificación en curso de dos apps legadas EN PRODUCCIÓN (Flask coordinador en Render, Reflex RRHH en un servidor NAS) hacia esta app. Ficha de contexto original: `/home/alcano/Documentos/mis_proyecto/CAMBIOS_PUESTO_PROYEC1/HANDOFF_UNIFICACION_FLUTTER.md` (mismo filesystem; puede estar desactualizada, ver nota abajo). Deliberadamente aislado del resto del código (el único cambio fuera de esta carpeta son ~15 líneas aditivas en `lib/ui/screens/home_screen.dart` para el punto de entrada al menú) para no arriesgar el deploy web de sanciones.

- **Fuente de datos real: `Cambios_nov_cambios`, proyecto `empleados-insevig`** — NO Google Sheets (eso quedó congelado como respaldo) y NO la tabla `cambios_puesto` de `sistema-sanciones-insevig` (esa es solo un snapshot histórico congelado de un momento dado, nada le escribe; no usarla como fuente para nada nuevo). Flask y Reflex ya escriben ahí directo con `service_role`; Flask/Reflex cachean esa tabla 15s en memoria, así que un cambio hecho desde Flutter puede tardar hasta 15s en reflejarse ahí (no es bug).
- **Cómo Flutter accede a `Cambios_nov_cambios`**: esa tabla tiene RLS activa con **cero políticas** (solo accesible por `service_role`) porque Flask/Reflex son backends propios de confianza y Flutter no lo es. El puente es la **Edge Function `cambios-puesto`** (desplegada en el proyecto `empleados-insevig`, código fuente solo en Supabase — no versionado en este repo, ver ahí si hace falta tocarla). `CambioPuestoService` le pega vía HTTP (`_llamarFuncion`), nunca a la tabla directo. Acciones: `crear`/`listar_mis`/`editar`/`eliminar` (coordinador, autenticado con el JWT de `sistema-sanciones-insevig`, verificado server-side contra `/auth/v1/user` de ese proyecto) y `listar_todos`/`procesar` (RRHH, autorizado confiando en el `rrhh_username`/`rrhh_rol` ya validados del lado cliente contra la RPC `rrhh_login` — mismo nivel de confianza que la sesión de Flask). La función replica 1:1 las reglas de `web_cambios_puesto/app.py`: dueño de fila = mismo `supervisor_nombre` y `procesado=false` para editar/eliminar, turno nuevo debe estar en `puestos_permitidos` (texto crudo) si esa lista no está vacía, los códigos de sección los calcula siempre el servidor.
- **Catálogo de turnos (`sec_turnos`/`sec_turnos_publico`) y `coordinador_permisos`** sí siguen en `sistema-sanciones-insevig` — son propios de esta app (UI, permisos de coordinador), no del sistema legado. `coordinador_permisos.turnos_permitidos` fue migrado desde `Cambios_nov_usuarios.puestos_permitidos`/`turnos_permitidos` (empleados-insevig) como snapshot; si cambian ahí, no se re-sincroniza solo.
- **`CatalogoEmpleadosService`** (`services/catalogo_empleados_service.dart`): construye en runtime el mapa departamento→turno y el autocompletado de empleado, leyendo `empleados` (activos, `estado='ACT'`) de `empleados-insevig` vía `SupabaseConfig.empleadosClient` — replica `departamento_seccion_map`/`buscar_empleados`/`DEPARTAMENTOS_EXCLUIDOS_COORDINADOR` de `app.py`.
- **Rol coordinador**: NO es un valor de `profiles.role` (el CHECK solo permite `supervisor`/`gerencia`/`rrhh`) — los coordinadores tienen `role='supervisor'` en `profiles`, y "ser coordinador de este módulo" se define por tener fila activa en `coordinador_permisos` (por `profile_id`) y en `Cambios_nov_usuarios` (por email, del lado de la Edge Function).
- **Motor de horas** (`lib/features/cambios_puesto/logic/`): port de `nomina.py` (tramos por día, prorrateo 25/50/100%, fuzzy matching calibrado). Usa *banker's rounding* (replicado a mano, `num.round()` de Dart no sirve) y umbrales de fuzzy matching específicos (85/85/60/90) que no se deben tocar sin volver a calibrar contra datos reales. Sin acceso a la hoja de nómina histórica (`BASE_TOTAL_SHEET_ID`), el motor usa el fallback documentado en el propio código fuente original (no es una simplificación nuestra). Todo cálculo es **estimado**, nunca oficial de nómina.
- **Probado en vivo** (2026-09-18) contra `Cambios_nov_cambios` real con una cuenta de coordinador real: listado y autocompletado de empleado funcionando. Sin probar aún el lado RRHH (falta una cuenta de prueba).

## Known gotchas
- **UUID validation before writing `sanciones`**: the last several commits fixed crashes from a non-UUID `supervisor_id`. `create_sancion_screen.dart` and `auth_provider.dart` both regex-check UUIDs before hitting Supabase. Preserve those guards; `supervisor_id` must come from `AuthProvider.currentUser!.id`.
- `test/widget_test.dart` is stale boilerplate referencing a counter widget that does not exist — `flutter test` fails until it is replaced. There are no real tests.
- `com.example.sistema_sanciones_insevig` Kotlin dir lingers alongside the real `com.insevig.sistema_sanciones_insevig` (applicationId, `minSdk 21`, `targetSdk 34`).

## CI/CD
- `.github/workflows/deploy.yml` runs on push to `main` and on PRs; the Pages **deploy** steps are gated to `refs/heads/main`.
- Build command is `flutter build web --release --base-href "/sistema_sanciones_insevig/"` — no `--web-renderer` flag (removed in current Flutter).
- Deployed at `https://<user>.github.io/sistema_sanciones_insevig/`. GitHub Pages source must be set to "GitHub Actions".
