# AGENTS.md

This file gives coding agents (OpenCode, etc.) the context they need to work
in this repo without re-deriving it from scratch every session.

## Project

A tool that analyzes user-submitted Go (baduk) games: KataGo scores each move
objectively (winrate/score loss), then an LLM turns the flagged moves into
natural-language teaching explanations. KataGo judges; the LLM explains — the
LLM is never asked to evaluate move quality on its own.

## Repo layout

```
/
├── frontend/          Next.js + React (Bun, TypeScript, Tailwind, Biome, Dockerfile)
├── backend/           FastAPI (Python, Dockerfile, entrypoint.sh), Postgres via SQLAlchemy + Alembic
├── scripts/           Optional native-dev setup helpers (install-backend.js, db-up.js)
├── compose.yaml       Primary Docker Compose stack (db, backend, frontend)
├── .gitattributes     Enforces LF line endings on *.sh scripts (for Windows clones)
├── package.json       Root script runner only — NOT a Bun workspace root.
│                      Do not add a "workspaces" field; frontend and backend
│                      are installed independently (see below).
└── AGENTS.md
```

There are two independent projects living in one repo, not a JS monorepo.
`frontend/node_modules` and `frontend/bun.lock` must stay inside `frontend/`
— do not hoist dependencies to the repo root. In Docker, `frontend_node_modules`
is stored in a named volume and `backend` installs dependencies directly into
the container image.

Note: `frontend/` may have its own auto-generated `AGENTS.md` (Next.js
tooling sometimes creates one). That file is scoped to Next.js-specific
conventions only — do not edit it or treat it as a substitute for this file.
This root `AGENTS.md` is the source of truth for the project as a whole.

## Setup (Docker — Primary)

Docker Compose is the primary, cross-platform setup and dev workflow. No
`backend/.env`, host Python venv, or manual KataGo installation is required on
first boot:

```bash
docker compose up --build   # or: bun dev
```

This builds `backend` (Python 3.12-slim-bookworm + cross-arch KataGo Eigen CPU
compiled from source + `net_b6c96.bin.gz` under `/opt/katago/`), builds
`frontend` (`oven/bun:1.3.5`), starts Postgres 16 (`db`), automatically runs
`alembic upgrade head` in `backend/entrypoint.sh`, and starts both dev servers
with hot reload.

Fast mock-only build (skip compiling KataGo):
```bash
INSTALL_KATAGO=false FORCE_MOCK_KATAGO=true docker compose up --build
```

Optional native host setup (not triggered by `bun install` anymore):
```bash
bun run frontend-i    # cd frontend && bun install
bun run backend-i     # node scripts/install-backend.js (creates backend/.venv)
```

## Commands

| Task              | Command                                                               |
|-------------------|-----------------------------------------------------------------------|
| Build images      | `bun setup` (`docker compose build`)                                  |
| Start full stack  | `bun dev` (`docker compose up --build`)                               |
| Start detached    | `bun dev:d` (`docker compose up --build -d`)                          |
| Stop stack        | `bun down` (`docker compose down`)                                    |
| Tail logs         | `bun logs` (`docker compose logs -f`)                                 |
| Frontend lint     | `bun run lint` (`docker compose exec frontend bun run lint`)          |
| Frontend lint fix | `docker compose exec frontend bun run lint:fix`                       |
| DB migration      | `docker compose exec backend alembic revision --autogenerate -m "..."`|
| DB upgrade        | `docker compose exec backend alembic upgrade head`                    |
| Backend KataGo test| `docker compose exec backend python tests/test_katago.py`            |
| Backend Worker test| `docker compose exec backend python tests/test_worker.py`            |
| Backend LLM test  | `docker compose exec backend python tests/test_llm.py`                |
| All backend tests | `bun run test` (runs KataGo, worker & LLM suites in container)        |
| Analyze custom SGF| `docker compose exec backend python tests/test_katago.py <path/to/game.sgf>` |
| Start DB only     | `bun db-up` (`docker compose up -d db`)                               |
| Stop DB only      | `bun db-down` (`docker compose stop db`)                              |

## Code style

- **Frontend**: Biome (not ESLint/Prettier — do not add either back). Tabs,
  double quotes, Tailwind class sorting on via `useSortedClasses` (nursery
  rule). Run `bun run lint` before considering frontend work done.
- **Backend**: standard PEP 8-ish style. Keep Pydantic models in `app/schemas/`,
  SQLAlchemy models in `app/models/`, business logic in `app/services/`,
  routes thin in `app/routers/`.

Current backend structure:

```
backend/
├── app/
│   ├── __init__.py
│   ├── main.py          FastAPI app instance + route registration (app.main:app)
│   ├── config.py         Settings loaded from .env via pydantic-settings
│   ├── database.py       SQLAlchemy engine/session setup
│   ├── models/           SQLAlchemy models
│   │   ├── __init__.py
│   │   └── game.py       User, Game, Move, AnalysisResult models + cascade rules
│   ├── schemas/          Pydantic request/response models
│   │   ├── __init__.py
│   │   ├── analysis.py   AnalysisResultResponse, MoveWithAnalysisResponse, GameAnalysisResponse
│   │   ├── game.py       GameCreate, GameResponse, GameSummaryResponse
│   │   └── move.py       MoveBase, MoveCreate, MoveResponse
│   ├── routers/          FastAPI route handlers
│   │   ├── __init__.py
│   │   └── games.py      POST /games, POST /games/upload, GET /games, GET /games/{id}, DELETE /games/{id}, POST /games/{id}/analyze, GET /games/{id}/analysis
│   ├── services/         Business logic
│   │   ├── __init__.py
│   │   ├── sgf_service.py     SGF parsing, encoding fallbacks, GTP coordinate formatting
│   │   ├── katago_service.py  KataGo wrapper, whole-game batching, pure-code threshold logic
│   │   └── llm_service.py     Google Gemini teaching explanations, structured output, fallback handling
│   └── workers/          Background job logic for full-game analysis
│       ├── __init__.py
│       └── analysis_worker.py Full-game analysis pipeline (KataGo pass + selective Gemini explanation pass)
├── Dockerfile            Multi-stage Python 3.12 + optional KataGo v1.19.0 Eigen CPU build
├── .dockerignore
├── entrypoint.sh         Runs `alembic upgrade head` before starting uvicorn
├── katago/               KataGo engine assets (Docker builds into /opt/katago/)
│   ├── analysis.cfg      Hardware-tuned CPU analysis config (2 threads, batch size 4, 100 max visits)
│   ├── bin/              KataGo executable for native runs (gitignored)
│   ├── models/           Neural network weights for native runs (gitignored)
│   └── logs/             KataGo engine runtime logs (gitignored; volume-mounted in Docker)
├── tests/                Test suite and testing helpers
│   ├── test_katago.py    Integration tests (verdicts, mock engine, real KataGo, SGF pipeline)
│   ├── test_worker.py    Worker orchestration and DB persistence tests
│   ├── test_llm.py       Gemini integration, prompt formatting, selective explanations & fallback tests
│   └── custom_sgfs/      Drop custom .sgf files here for manual testing (gitignored, .gitkeep tracked)
├── alembic/              Migrations (94848062fa97_initial_tables.py applied)
├── .venv/                Python virtual environment (gitignored)
├── requirements.txt
└── .env                  Local secrets (gitignored)
```

- Prefer explicit, typed code on both sides (TypeScript strict, Python type
  hints) over clever/implicit patterns.

## Current Project Status & Completed Modules

1. **Phase 1: Database & Migrations (Complete)**
   - PostgreSQL 16 runs via the `db` service in `compose.yaml` (with `pgdata` volume and `alembic upgrade head` run automatically by `backend/entrypoint.sh`; `scripts/db-up.js` remains for optional native runs).
   - Dynamic `.env` parsing in `scripts/db-up.js` and absolute path resolution in `app/config.py`.
   - Models: `User`, `Game`, `Move`, `AnalysisResult`.
   - Cascading deletion verified at Postgres DDL level (`ondelete="CASCADE"`) and SQLAlchemy level (`cascade="all, delete-orphan"`).
   - Migration `94848062fa97_initial_tables.py` applied; zero drift.

2. **Phase 2: SGF Ingestion & API Endpoints (Complete)**
   - `app/services/sgf_service.py`: Multi-encoding decoder (UTF-8, UTF-8-SIG, GBK, Shift-JIS, ISO-8859-1), metadata extraction, board size detection (`board_size`), and GTP coordinate formatting.
   - `app/routers/games.py`: JSON game creation (`POST /games`), multipart file upload (`POST /games/upload`), list games with move counts (`GET /games`), game details (`GET /games/{id}`), and delete (`DELETE /games/{id}`).

3. **Phase 3: KataGo Analysis Wrapper (Complete)**
   - `app/services/katago_service.py`:
     - Protocol/ABC `KataGoEngine` with `MockKataGoEngine` (instant zero-CPU tests) and `RealKataGoEngine`.
     - Subprocess management communicating with `katago analysis` over JSON lines via stdin/stdout.
     - **Whole-game batching** (`analyzeTurns: [0..N]`) for single-roundtrip MCTS tree reuse.
     - **Pure-code verdict calculation** (`calculate_verdict`): thresholds for `good`, `neutral`, `mistake`, `blunder` purely from `score_loss` and `winrate_loss`. KataGo is ground truth — LLM never assigns verdicts.
     - Tuned for low-power/mobile multi-core CPUs (e.g. Surface laptop): 2 threads, batch size 4, 100 max visits, `net_b6c96` neural net (~3.7 MB).
     - Factory function `get_katago_engine()` with automatic graceful fallback to mock mode if binary/model is absent.
   - `tests/test_katago.py`: Full integration test suite + custom SGF testing runner (`tests/custom_sgfs/`).

4. **Phase 4: Job Orchestration / Background Worker (Complete)**
   - Asynchronous worker (`backend/app/workers/analysis_worker.py`: `process_game_analysis`) that executes KataGo evaluations, manages state transitions (`pending` -> `analyzing` -> `completed` / `failed`), and performs idempotent upserts into `analysis_results`.
   - Schemas in `backend/app/schemas/analysis.py`: `AnalysisResultResponse`, `MoveWithAnalysisResponse`, `GameAnalysisResponse`, `AnalysisTriggerResponse`.
   - Endpoints in `backend/app/routers/games.py`:
     - `POST /games/{id}/analyze`: Triggers or re-runs background analysis (202 Accepted).
     - `GET /games/{id}/analysis`: Retrieves full game details and move evaluations.
   - Integration test suite `backend/tests/test_worker.py` passing 100%.

5. **Phase 6: LLM Teaching Explanation Pass (Complete)**
   - `backend/app/services/llm_service.py`: Google Gemini API (`gemini-3.8-flash`) integration via `google-genai` SDK using structured JSON schema output (`GameExplanationsPayload`).
   - Persona: Experienced, encouraging Go coach explaining *why* the played move was faulty and *what* KataGo's recommended alternative achieves (shape, eye space, sente/gote, thickness/weakness).
   - Strict selective execution: called ONLY for flagged moves (`mistake` and `blunder`). Unflagged moves (`good` and `neutral`) remain `explanation = None`.
   - Resilient error handling: if the Gemini API key is missing or an error occurs (503 high demand, quota, network), it populates `"There was an error with the LLM response. Please try again later."` without crashing or aborting engine evaluation.
   - Integrated into `analysis_worker.py` and persisted into `analysis_results.explanation`.
   - Test suite `backend/tests/test_llm.py` passing 100%.

6. **Dockerization (Complete)**
   - `compose.yaml`: Orchestrates `db` (`postgres:16-alpine`), `backend` (`backend/Dockerfile`), and `frontend` (`frontend/Dockerfile`) with healthchecks, persistent volumes, and hot reload.
   - KataGo (`v1.19.0`, Eigen CPU) and `net_b6c96.bin.gz` are compiled/fetched into `/opt/katago/` inside the image so `./backend:/app` bind mounts don't shadow them (`INSTALL_KATAGO=false FORCE_MOCK_KATAGO=true` skips compiling).
   - `backend/entrypoint.sh` runs `alembic upgrade head` automatically on container boot.
   - `backend/.env` is loaded optionally (`required: false`); Compose overrides `DATABASE_URL` and `KATAGO_*` inside the container.

7. **Next Immediate Phase: Phase 7 — User Authentication & Game Ownership (Google OAuth)**
   - Complete technical specification and console setup guide documented in `AUTH_PLAN.md`.
   - **Google OAuth Only**: Bypass standard email/password signup to avoid email verification and password resets.
   - **Mandatory Authentication**: Unauthenticated guests are not allowed to upload or analyze games; all games are strictly linked to `user_id = current_user.id`.
   - User database model: Add `google_id`, `display_name`, and `avatar_url` to `users` table via Alembic migration (`alembic revision --autogenerate -m "add google_id and profile fields to users"`).
   - Security utilities: JWT access token issuance and verification via `pyjwt`, token verification via `google-auth` (`verify_oauth2_token`).
   - Authentication endpoints (`backend/app/routers/auth.py`):
     - `POST /auth/google`: Verify Google ID token, upsert user in DB, and issue backend access token.
     - `GET /auth/me`: Return authenticated user info and game count.
   - Dependency `get_current_user` in FastAPI for route protection (enforces 401 on unauthenticated access).
   - Multi-tenant game ownership:
     - `POST /games` and `POST /games/upload` require auth and associate `user_id = current_user.id`.
     - `GET /games` requires auth and filters to list only the logged-in user's games.
     - `GET /games/{id}`, `DELETE /games/{id}`, and `POST /games/{id}/analyze` verify that `game.user_id == current_user.id` (prevent cross-user access/modification).

8. **Subsequent Phases**:
   - **Phase 8: Frontend Consumption Contract**: Validate Next.js API client models and auth headers.
   - **Phase 9: Frontend UI**: Next.js 15 UI with auth forms, SGF file uploader, interactive Go board viewer, winrate graph timeline, and teaching explanation sidebar.

## Architecture rules an agent should not violate

1. **KataGo output is ground truth for move quality.** Score loss / winrate
   delta determines verdicts (good/neutral/mistake/blunder) via pure code
   logic in `app/services/` — never ask the LLM to assign a verdict.
2. **The LLM is only called for flagged moves**, not every move in a game.
   Don't remove the filtering step to "simplify" — it's a deliberate cost and
   quality control.
3. **LLM failures must degrade gracefully.** An LLM API error, quota limit, or
   demand spike must populate the user-facing fallback error message and must
   never fail or roll back the objective KataGo evaluation.
4. **Long-running analysis (KataGo pass + LLM calls) runs as a background
   job**, not inline in a request/response cycle. Don't add a synchronous
   endpoint that blocks on a full game analysis.
5. **Never commit `.env`, API keys, or DB credentials.** Each project keeps
   its own env file (`backend/.env`, and `frontend/.env.local` if ever
   needed) — there is no shared root `.env`. If you introduce a new secret,
   add a documented, no-real-values entry to that project's `.env.example`
   (e.g. `backend/.env.example`), creating that file if it doesn't exist yet.

## Database

- Tables: `users`, `games`, `moves`, `analysis_results`.
- All schema changes go through Alembic migrations — never hand-edit the DB
  or use `Base.metadata.create_all()` outside of local scratch scripts.

## When adding dependencies

- Frontend: `cd frontend && bun add <pkg>` — never install into the repo root.
  Rebuild the container afterwards (`docker compose build frontend`).
- Backend: install into the activated `.venv` (or container), re-run
  `pip freeze > requirements.txt` from `backend/` so it stays in sync, then
  rebuild the container (`docker compose build backend`).

## Testing changes

Before declaring a task done:
- Frontend: `docker compose exec frontend bun run lint` (or `bun run lint`)
  passes, and the `frontend` service boots without errors on `:3000`.
- Backend: `backend` service boots without errors on `:8000`, `/health`
  responds OK, and relevant endpoint(s) are verified via `/docs` or `curl`.
- Run the full backend test suite:
  ```bash
  bun run test
  # Or explicitly:
  docker compose exec backend python tests/test_katago.py \
    && docker compose exec backend python tests/test_worker.py \
    && docker compose exec backend python tests/test_llm.py
  ```
  All tests must pass. When adding new engine, auth, or analysis capabilities, add
  corresponding unit/integration tests to `backend/tests/`.