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

- No code generation step. Hive adapters are **hand-written** (see Offline System). `build_runner` / `hive_generator` are in `dev_dependencies` but unused — do not run `build_runner`.
- CI pins Flutter `3.32.5`. Local `flutter analyze` currently reports issues; the CI analyze step is `continue-on-error`.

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

### Offline System (mobile only, `lib/core/offline/`)
- **`OfflineDatabase`**: 4 Hive boxes — `empleados_offline`, `sanciones_offline`, `sync_queue`, `metadata`.
- **Hive adapters are hand-written** in `offline_database.dart`: `EmpleadoModelAdapter` (`typeId = 0`) and `SancionModelAdapter` (`typeId = 1`). Both serialize via the model's `toMap()` / `fromMap()` as a Hive map — so adding a model field needs no adapter change, just `toMap`/`fromMap`.
- **`OfflineManager`**: connectivity listener triggers `_processSyncQueue()`. Queued op types: `create_sancion`, `update_sancion`, `change_status`. Employee sync (`_syncEmpleados`) is a full refetch — incremental sync is a TODO.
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
Unificación en curso de dos apps legadas en producción (Flask coordinador + Reflex RRHH, datos en Google Sheets) hacia esta app. Ficha completa de contexto: `/home/alcano/Documentos/mis_proyecto/CAMBIOS_PUESTO_PROYEC1/HANDOFF_UNIFICACION_FLUTTER.md` (mismo filesystem). Deliberadamente aislado del resto del código (nada en `lib/core/` o `lib/ui/` fue tocado) para no arriesgar el deploy web de sanciones.

- **Backend**: mismo proyecto Supabase que sanciones (`sistema-sanciones-insevig`). Tablas: `cambios_puesto` (ex `cambios_horario`, esquema real de 24 columnas, renombrado para claridad: `turno_*_cod`/`departamento_*`/`turno_*_texto` en vez del confuso `PUESTO_*_COD`/`PUESTO_*_NOM` heredado de Sheets), `sec_turnos` (558 turnos reales, sembrados desde `dbtablas` de `empleados-insevig`; columna `nombre` trae el sueldo embebido — usar la vista **`sec_turnos_publico`** para cualquier pantalla de coordinador, la tabla base solo es legible por `rrhh`/`gerencia`), `coordinador_permisos` (8 coordinadores migrados desde `Cambios_nov_usuarios`, `turnos_permitidos text[]` = códigos de `sec_turnos`, array vacío = sin restricción), `usuarios_rrhh` (login legado username+SHA-256, **RLS totalmente bloqueada** — verificar vía la función RPC `rrhh_login(username, password)`, SECURITY DEFINER, nunca expone el hash).
- **Rol coordinador**: NO es un valor de `profiles.role` (el CHECK solo permite `supervisor`/`gerencia`/`rrhh`) — los 8 coordinadores tienen `role='supervisor'` en `profiles`, y "ser coordinador de este módulo" se define por tener fila en `coordinador_permisos`.
- **Migración de datos histórica pendiente**: ~9100 filas de la hoja Google Sheets `CAMBIOS_TODOS` (spreadsheet `14Dt88P434vkUCB8XkWWcZYZcgX7X_a3oM6gYvp5ckcQ`) todavía NO están migradas — bloqueado porque esa hoja no es accesible desde la cuenta Google conectada a este proyecto (las apps legadas usan una cuenta de servicio distinta). Pedirle al usuario que comparta la hoja o entregue un export.
- **Motor de horas** (`lib/features/cambios_puesto/logic/`): port de `nomina.py` (tramos por día, prorrateo 25/50/100%, fuzzy matching calibrado). Usa *banker's rounding* (replicado a mano, `num.round()` de Dart no sirve) y umbrales de fuzzy matching específicos (85/85/60/90) que no se deben tocar sin volver a calibrar contra datos reales. Sin acceso a la hoja de nómina histórica (`BASE_TOTAL_SHEET_ID`), el motor usa el fallback documentado en el propio código fuente original (no es una simplificación nuestra). Todo cálculo es **estimado**, nunca oficial de nómina.

## Known gotchas
- **UUID validation before writing `sanciones`**: the last several commits fixed crashes from a non-UUID `supervisor_id`. `create_sancion_screen.dart` and `auth_provider.dart` both regex-check UUIDs before hitting Supabase. Preserve those guards; `supervisor_id` must come from `AuthProvider.currentUser!.id`.
- `test/widget_test.dart` is stale boilerplate referencing a counter widget that does not exist — `flutter test` fails until it is replaced. There are no real tests.
- `com.example.sistema_sanciones_insevig` Kotlin dir lingers alongside the real `com.insevig.sistema_sanciones_insevig` (applicationId, `minSdk 21`, `targetSdk 34`).

## CI/CD
- `.github/workflows/deploy.yml` runs on push to `main` and on PRs; the Pages **deploy** steps are gated to `refs/heads/main`.
- Build command is `flutter build web --release --base-href "/sistema_sanciones_insevig/"` — no `--web-renderer` flag (removed in current Flutter).
- Deployed at `https://<user>.github.io/sistema_sanciones_insevig/`. GitHub Pages source must be set to "GitHub Actions".
