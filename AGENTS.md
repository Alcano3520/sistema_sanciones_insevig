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
- Large screens (>1200 lines) get split: self-contained chunks move to `lib/ui/screens/<screen_name>/` as top-level functions taking `BuildContext`+data explicitly (`context.mounted`, not `State.mounted`); logic shared by 2+ screens goes in `lib/ui/widgets/` instead (see `foto_evidencia_picker.dart`, `firma_section.dart`)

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
- Flutter version pinned to `3.35.7` (needs `initialValue` on `DropdownButtonFormField`/`Switch`, missing before 3.35.0). `compileSdk 36`/AGP `8.9.1`, Gradle wrapper stays `8.12`. `permission_handler` pinned `^12.0.1` (13.x needs compileSdk 37). No `--web-renderer` flag (removed in current Flutter)
- Analysis step: `flutter analyze --fatal-infos` (non-blocking)

## Módulo "Cambios de Puesto" (`lib/features/cambios_puesto/`)
- Unifica dos apps legadas EN PRODUCCIÓN (Flask coordinador en Render, Reflex RRHH en NAS) hacia esta app. Contexto: CLAUDE.md sección propia (más detallada y actualizada), y `/home/alcano/Documentos/mis_proyecto/CAMBIOS_PUESTO_PROYEC1/HANDOFF_UNIFICACION_FLUTTER.md` (puede estar desactualizado).
- Deliberadamente aislado — solo toca `lib/ui/screens/home_screen.dart` (punto de entrada al menú, ~15 líneas aditivas).
- **Datos reales en `Cambios_nov_cambios` (proyecto `empleados-insevig`)**, NO en `cambios_puesto` (sistema-sanciones-insevig; esa es un snapshot congelado, no una fuente viva) ni en Google Sheets (congelado como respaldo). Acceso vía la Edge Function `cambios-puesto` (desplegada en empleados-insevig, RLS de esa tabla no permite cliente directo) — `CambioPuestoService` le pega por HTTP, nunca a la tabla.
- `sec_turnos`/`sec_turnos_publico`/`coordinador_permisos` sí siguen en sistema-sanciones-insevig (propios de la UI de esta app). Rol coordinador = fila en `coordinador_permisos` + `Cambios_nov_usuarios`, no un valor de `profiles.role`.

## Testing
- Default boilerplate test in `test/widget_test.dart` — does NOT match actual app (references a counter widget that doesn't exist). Would fail if run.

## Code Gen
- **None.** Hive adapters are hand-written in `lib/core/offline/offline_database.dart` (`EmpleadoModelAdapter` typeId 0, `SancionModelAdapter` typeId 1), delegating to the model's `toMap()`/`fromMap()`. `build_runner`/`hive_generator` were removed from dev_deps (2026-09-19) — unused, no `.g.dart` files or `part` directives anywhere.

## Pagination (gotcha)
- PostgREST caps requests at 1000 rows. `SancionService` list reads go through `_fetchAllPaged()` to page past that (older sanciones were silently missing from Historial). New `sanciones` list queries must use it.
