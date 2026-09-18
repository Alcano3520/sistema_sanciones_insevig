# AGENTS.md

## Stack
- Flutter 3.13+ / Dart 3.1+, Provider state management
- **Two Supabase projects**: `empleados-insevig` (read-only employees) + `sistema-sanciones-insevig` (auth + sanctions)
- Hive local storage (mobile only), `connectivity_plus` for offline detection

## Key Commands
```bash
flutter pub get
flutter analyze
flutter build web --release --base-href "/sistema_sanciones_insevig/"
```

## Architecture
- **Web**: online-only, direct Supabase, no Hive
- **Mobile**: Hive offline cache, sync via `OfflineManager`, check `kIsWeb` for branching
- Entrypoint: `lib/main.dart` — initializes Supabase dual clients, then Hive (mobile only), pre-caches employees
- Auth: Supabase Auth + custom `profiles` table (NOT `usuarios`)
- Two Supabase clients: `SupabaseConfig.empleadosClient` (table: `empleados`) and `SupabaseConfig.sancionesClient` (tables: `sanciones`, `profiles`)
- `SancionService` uses JOIN for supervisor names: `*, profiles!sanciones_supervisor_id_fkey(full_name)`

## Database Tables
- **`empleados`** (empleados-insevig project): read-only employee data
- **`profiles`** (sistema-sanciones-insevig): `id` (UUID PK, FK to auth.users), `email`, `full_name`, `role`, `department`, `is_active`
- **`sanciones`** (sistema-sanciones-insevig): sanctions with `supervisor_id` FK → `profiles.id`

## Roles
`supervisor` | `gerencia` | `rrhh` | `aprobador` | `admin`
- `canCreateSanciones`: supervisor, gerencia, admin
- `canApprove`: aprobador, gerencia, rrhh, admin
- `canViewAllSanciones`: gerencia, rrhh, admin

## CI/CD
- GitHub Actions deploys web to GitHub Pages on push to `main`
- Flutter version pinned to `3.32.5`. No `--web-renderer` flag (removed in current Flutter)
- Analysis step: `flutter analyze --fatal-infos` (non-blocking)

## Módulo "Cambios de Puesto" (`lib/features/cambios_puesto/`)
- Unifica dos apps legadas (Flask coordinador + Reflex RRHH, datos en Sheets) hacia esta app. Contexto completo: CLAUDE.md, sección propia, y `/home/alcano/Documentos/mis_proyecto/CAMBIOS_PUESTO_PROYEC1/HANDOFF_UNIFICACION_FLUTTER.md`.
- Deliberadamente aislado — no toca `lib/core/` ni `lib/ui/`.
- Mismo proyecto Supabase que sanciones. Tablas nuevas: `cambios_puesto`, `sec_turnos` (+ vista `sec_turnos_publico` sin sueldo para coordinadores), `coordinador_permisos`. Rol coordinador = fila en `coordinador_permisos`, no un valor de `profiles.role`.
- Migración de ~9100 filas históricas de Google Sheets: bloqueada, falta acceso a la hoja.

## Testing
- Default boilerplate test in `test/widget_test.dart` — does NOT match actual app (references a counter widget that doesn't exist). Would fail if run.

## Code Gen
- **None.** Hive adapters are hand-written in `lib/core/offline/offline_database.dart` (`EmpleadoModelAdapter` typeId 0, `SancionModelAdapter` typeId 1), delegating to the model's `toMap()`/`fromMap()`. `build_runner`/`hive_generator` are in dev_deps but unused — do not run `build_runner`.

## Pagination (gotcha)
- PostgREST caps requests at 1000 rows. `SancionService` list reads go through `_fetchAllPaged()` to page past that (older sanciones were silently missing from Historial). New `sanciones` list queries must use it.
