# Go Game Instructor

Upload a recent Go (baduk) game and get move-by-move teaching: what was good,
what was a mistake, and why — powered by KataGo (objective move evaluation)
and an LLM (natural-language explanation).

KataGo judges. The LLM explains. The LLM is never asked to evaluate move
quality on its own — it only turns KataGo's numbers into a teaching
explanation for the moves KataGo flagged as significant.

## Stack

**Frontend** — `frontend/`
- Next.js + React + TypeScript
- Tailwind CSS
- Biome (linting/formatting — not ESLint/Prettier)
- Bun (package manager + runtime)

**Backend** — `backend/`
- FastAPI (Python)
- Postgres, via SQLAlchemy + Alembic migrations
- KataGo (analysis engine, run as a local process)
- Google Gemini API (`gemini-3.8-flash` for move explanations)

**Repo structure** — two independent projects in one repo (not a JS
monorepo/workspace):

```
/
├── frontend/       Next.js app (+ Dockerfile)
├── backend/        FastAPI app (+ Dockerfile, entrypoint.sh)
├── scripts/        Optional native-dev setup helpers
├── compose.yaml    Docker Compose orchestration (db, backend, frontend)
├── package.json    Root script runner (Docker Compose wrappers)
└── AGENTS.md        Context for AI coding agents working in this repo
```

## Prerequisites

- [Docker](https://www.docker.com/) (Docker Desktop on macOS/Windows, or Docker Engine + Compose plugin on Linux)
- *(Optional)* [Bun](https://bun.sh) if you want to run the `bun setup` / `bun dev` shortcuts from `package.json`
- *(Optional)* A Google Gemini API key (in `backend/.env` for LLM teaching explanations; without it, KataGo analysis still runs and flagged moves display a fallback error message)

## Features & Current Status

- [x] **PostgreSQL & Migrations**: Containerized Postgres 16 via Docker Compose (`db` service with healthcheck and persistent volume), automatic `alembic upgrade head` on backend startup, SQLAlchemy 2.0 ORM models (`User`, `Game`, `Move`, `AnalysisResult`), and cascading deletions.
- [x] **SGF Ingestion Service**: Robust parsing with `sgfmill` supporting multi-encoding fallback (UTF-8, UTF-8-SIG, GBK, Shift-JIS, ISO-8859-1), metadata extraction, board size detection (`SZ`), and GTP coordinate translation (`Q16`, pass = `None`).
- [x] **Game API Endpoints**:
  - `POST /games`: Ingest game via raw SGF JSON.
  - `POST /games/upload`: Drag-and-drop file upload (`.sgf`, `.txt`).
  - `GET /games`: Paginated list of game summaries with move counts.
  - `GET /games/{id}`: Detailed game view with full ordered move sequence.
  - `DELETE /games/{id}`: Cascading deletion.
  - `POST /games/{id}/analyze`: Trigger background KataGo analysis.
  - `GET /games/{id}/analysis`: Fetch move evaluations, verdicts, and suggested alternatives.
- [x] **KataGo Analysis Service**:
  - **Real KataGo Subprocess**: Communicates with `katago analysis` via stdin/stdout JSON lines using whole-game batching (`analyzeTurns: [0..N]`) for single-roundtrip MCTS tree reuse.
  - **Pure-Code Verdict Logic**: Deterministic threshold calculation (`good`, `neutral`, `mistake`, `blunder`) from `score_loss` and `winrate_loss`. KataGo is ground truth — the LLM never evaluates moves.
  - **CPU-Tuned Engine**: Compiled automatically inside the backend Docker image (`v1.19.0`, Eigen CPU backend — works on both `amd64` and `arm64`) with the lightweight `b6c96` neural net (~3.7 MB).
  - **Mock Engine Fallback**: Deterministic `MockKataGoEngine` for offline development, testing, and CI without CPU overhead.
- [x] **Custom SGF Testing Runner**: Drop custom `.sgf` files into `backend/tests/custom_sgfs/` (gitignored) to run standalone evaluation and view flagged mistake/blunder tables.
- [x] **Background Job Orchestration (Phase 4)**: Asynchronous worker (`process_game_analysis`) that executes KataGo evaluations, handles state transitions (`pending` -> `analyzing` -> `explaining` -> `completed` / `failed`), and performs idempotent upserts into `analysis_results`.
  - `POST /games/{id}/analyze`: Trigger or re-run background analysis (202 Accepted).
  - `GET /games/{id}/analysis`: Retrieve full move-by-move evaluations with verdicts, score leads, losses, and best moves.
- [x] **LLM Teaching Explanations (Phase 6)**: Google Gemini API (`gemini-3.8-flash`) integration with structured JSON generation.
  - Strictly called for flagged moves (`mistake` and `blunder` only) to explain why the move was faulty and why the engine's suggested move is better.
  - Unflagged moves (`good` and `neutral`) remain `None`.
  - Graceful degradation: API failure or missing keys populate `"There was an error with the LLM response. Please try again later."` without breaking engine evaluations.
- [ ] **User Authentication & Game Ownership (Phase 7)**:
  - Add `hashed_password` to `users` table via Alembic migration.
  - Auth endpoints: `POST /auth/register`, `POST /auth/login`, `GET /auth/me` using JWT and bcrypt.
  - Multi-tenant game scoping: users can only view, analyze, and delete their own games.
- [ ] **Frontend UI (Phase 8)**: Next.js 15 interactive Go board viewer, evaluation graphs, auth forms, and teaching explanation sidebar.

## Quick Start (Docker)

Clone the repo, then from the root run:

```bash
docker compose up --build
```

(Or `bun dev` if you have Bun installed — it wraps `docker compose up --build`.)

That single command:
1. Starts PostgreSQL 16 (`db`) with a persistent `pgdata` volume and waits for it to be healthy.
2. Builds the FastAPI backend image with Python 3.12, KataGo (`v1.19.0`, Eigen CPU), and the `net_b6c96` model weights (cached after the first build — expect the very first build to take ~3–5 minutes).
3. Runs `alembic upgrade head` automatically and starts `uvicorn` with hot reload.
4. Builds and starts the Next.js frontend with Bun and hot reload.

No `backend/.env`, Python venv, or manual KataGo installation is required for first boot.

- Frontend: http://localhost:3000
- Backend: http://localhost:8000
- Backend API docs (Swagger): http://localhost:8000/docs
- Health check: http://localhost:8000/health

### Optional: Adding Secrets (`backend/.env`)

To supply `GEMINI_API_KEY` (or customize local settings), copy the example file:

```bash
cp backend/.env.example backend/.env
```

Docker Compose loads `backend/.env` automatically (`required: false`) and overrides `DATABASE_URL` and `KATAGO_*` inside the container so host and Docker configs do not conflict.

### Fast Mock-Only Build (Skip Compiling KataGo)

If you want a near-instant first build without compiling KataGo:

```bash
INSTALL_KATAGO=false FORCE_MOCK_KATAGO=true docker compose up --build
```

On x86-64 CPUs with AVX2 support, you can optionally speed up KataGo compilation/inference by passing `KATAGO_USE_AVX2=1`:

```bash
KATAGO_USE_AVX2=1 docker compose up --build
```

## Testing & Analyzing SGFs

With the stack running (`docker compose up -d`), run the backend test suites:

```bash
# 1. Engine & SGF tests
docker compose exec backend python tests/test_katago.py

# 2. Worker & DB persistence tests
docker compose exec backend python tests/test_worker.py

# 3. LLM explanation & Gemini fallback tests
docker compose exec backend python tests/test_llm.py
```

(Or run all three with `bun run test`.)

### Analyzing Custom SGF Files

You can test any `.sgf` file using the standalone KataGo runner:

1. **Auto-scan directory**: Drop any `.sgf` files into `backend/tests/custom_sgfs/` (this directory is gitignored so games stay private), then run:
   ```bash
   docker compose exec backend python tests/test_katago.py
   ```
2. **Analyze a specific file**:
   ```bash
   docker compose exec backend python tests/test_katago.py tests/custom_sgfs/my_game.sgf
   ```

It will print game metadata, analysis duration, speed (ms/move), and a table of all flagged mistakes and blunders with score losses and KataGo's suggested alternatives.

## Useful Commands

| Command (`bun`)     | Underlying Docker Command                            | What it does                               |
|---------------------|------------------------------------------------------|--------------------------------------------|
| `bun setup`         | `docker compose build`                               | Build container images                     |
| `bun dev`           | `docker compose up --build`                          | Build & start full stack with hot reload   |
| `bun dev:d`         | `docker compose up --build -d`                       | Build & start in the background            |
| `bun down`          | `docker compose down`                                | Stop and remove containers                 |
| `bun logs`          | `docker compose logs -f`                             | Tail logs for all services                 |
| `bun run test`      | `docker compose exec backend python tests/...`       | Run KataGo, worker & LLM integration tests |
| `bun run lint`      | `docker compose exec frontend bun run lint`          | Run Biome checks on frontend               |
| `bun db-up`         | `docker compose up -d db`                            | Start only PostgreSQL                      |
| `bun db-down`       | `docker compose stop db`                             | Stop PostgreSQL                            |

Common container commands:

```bash
# Database migrations
docker compose exec backend alembic revision --autogenerate -m "message"
docker compose exec backend alembic upgrade head

# Frontend lint auto-fix
docker compose exec frontend bun run lint:fix

# Reset database volume (destructive)
docker compose down -v
```

## Optional: Running Natively (Without Docker for App Services)

The original host-run scripts remain available in `scripts/` and `package.json` (`bun frontend-i`, `bun backend-i`, `bun frontend-dev`, `bun backend-dev`) if you prefer running Python 3.10+ and Bun directly on your machine. Running `bun install` at the root no longer auto-triggers backend venv installation.

### Native KataGo Setup (Binary & Neural Net)

When running the backend outside Docker, KataGo requires a local binary and neural network weights:

1. **KataGo Binary**: Place the executable in `backend/katago/bin/katago` (e.g. **KataGo v1.18.1** CPU/Eigen AVX2 prebuilt release):

   **Linux (x64)**:
   ```bash
   mkdir -p backend/katago/bin
   curl -L -o /tmp/katago.zip https://github.com/lightvector/KataGo/releases/download/v1.18.1/katago-v1.18.1-eigenavx2-linux-x64.zip
   unzip -j /tmp/katago.zip katago -d backend/katago/bin/
   chmod +x backend/katago/bin/katago
   rm /tmp/katago.zip
   ```

   **Windows (x64)**:
   Download [`katago-v1.18.1-eigenavx2-windows-x64.zip`](https://github.com/lightvector/KataGo/releases/download/v1.18.1/katago-v1.18.1-eigenavx2-windows-x64.zip), extract `katago.exe`, and place it in `backend/katago/bin/katago.exe`.

   **macOS / Other**:
   Install via Homebrew (`brew install katago`) or download the corresponding release build from [KataGo Releases](https://github.com/lightvector/KataGo/releases). If installed via package manager, update `KATAGO_PATH` in `backend/.env`.

2. **Neural Network Model**: Download the lightweight `b6c96` network (`g170-b6c96-s175395328-d26788732`, ~3.7 MB) to `backend/katago/models/net_b6c96.bin.gz`:
   ```bash
   mkdir -p backend/katago/models
   curl -L -o backend/katago/models/net_b6c96.bin.gz \
     https://katagoarchive.org/g170/neuralnets/g170-b6c96-s175395328-d26788732.bin.gz
   ```
   *(If binary or model files are missing, the backend gracefully falls back to `MockKataGoEngine`.)*

3. **Native `backend/.env`**: Copy `backend/.env.example` to `backend/.env` and set `DATABASE_URL` (e.g. `postgresql://postgres:password@localhost:5432/godb`) and `GEMINI_API_KEY`.

## Architecture notes

1. **KataGo is ground truth**: Move evaluations and score losses are computed
   objectively by KataGo. Move verdicts (`good`, `neutral`, `mistake`, `blunder`)
   are assigned via pure code thresholds — never by the LLM.
2. **Selective LLM explanations**: The LLM is only called for flagged moves
   (mistakes and blunders), receiving structured board context, the move played,
   KataGo's recommended alternative, and the score delta.
3. **Asynchronous processing**: Full-game KataGo evaluation and LLM explanation passes
   run as background jobs, updating game status (`pending` -> `analyzing` -> `explaining` -> `completed`).
4. **Independent stacks**: Next.js frontend (Bun) and FastAPI backend (Python)
   live side-by-side in separate Docker containers (with optional native `.venv`
   development) and isolated dependencies/configurations.

See `AGENTS.md` for conventions and architectural guidelines for AI coding agents.