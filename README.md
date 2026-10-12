# NexusAI (Local-Models Variant) — Student Wellbeing and Career Co-Pilot

**A multi-agent web platform that scores a student's distress risk from behaviour, chat sentiment and mood surveys, routes chat messages to a wellbeing, career or crisis agent, and alerts a human counselor when risk is high. This copy runs DistilBERT, Whisper and sentence-transformers locally.**

![Python](https://img.shields.io/badge/Python-3776AB?style=flat&logo=python&logoColor=white) ![FastAPI](https://img.shields.io/badge/FastAPI-009688?style=flat&logo=fastapi&logoColor=white) ![PyTorch](https://img.shields.io/badge/PyTorch-EE4C2C?style=flat&logo=pytorch&logoColor=white) ![Hugging Face](https://img.shields.io/badge/Transformers-FFD21E?style=flat&logo=huggingface&logoColor=black) ![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=flat&logo=postgresql&logoColor=white) ![scikit-learn](https://img.shields.io/badge/scikit--learn-F7931E?style=flat&logo=scikit-learn&logoColor=white) ![FAISS](https://img.shields.io/badge/FAISS-0467DF?style=flat&logo=meta&logoColor=white) ![React](https://img.shields.io/badge/React-61DAFB?style=flat&logo=react&logoColor=black) ![TypeScript](https://img.shields.io/badge/TypeScript-3178C6?style=flat&logo=typescript&logoColor=white) ![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat&logo=docker&logoColor=white)

## Overview

This repo and `NexusAI` hold the same project: a prototype safety net for college students. A student does a short mood check-in and chats with an assistant; the system combines three signals into one risk score, adapts the assistant's reply to that score, and puts an alert on a counselor dashboard when the score or the wording of a message looks serious. The same app also offers career help: resume parsing, a 12-week roadmap, job-market lookups and mock interviews.

How this copy relates to `NexusAI`: I compared the two file by file. The frontend, agent logic, routers, models, migrations and tests are byte-identical. The differences are in how the machine-learning pieces run. This copy runs them on your own machine (a DistilBERT sentiment model, Whisper `small` for speech, sentence-transformers for embeddings) and prefers a local Ollama LLM, whereas `NexusAI` calls Groq for sentiment, speech and the LLM and uses fastembed. From the docstrings in `NexusAI` ("replaces local DistilBERT"), I read this copy as the earlier version and `NexusAI` as the lighter one that followed. I could not confirm that from commit history. This copy additionally has a `.codesandbox/` bootstrap for running the stack in a CodeSandbox DevBox.

Status: a prototype built as a team project, not a deployed or clinically validated product. Things I found when reading the code:

- **The backend will not start as committed.** In `backend/src/main.py`, `app.add_middleware(OriginValidationMiddleware, ...)` is called before the `OriginValidationMiddleware` class is defined further down the file, which raises a `NameError` at import. `NexusAI` has this block in the right order. Moving the `add_middleware` call below the class fixes it. I have not run the code; this is from reading the file.
- The anomaly model is an IsolationForest trained on synthetic "healthy" data generated in code, not on real student data.
- The sentiment model is a general positive/negative classifier (SST-2) whose output is mapped to a "distress" score. It is not a distress or mental-health model.
- The job-market server returns mock postings unless LinkedIn credentials are set, and flags those responses with `is_mock`.
- The mic button in the chat panel has no handler yet; the `/wellbeing/voice-chat` endpoint exists on the backend.
- The skill radar chart scores each skill with a deterministic hash of its name, so it shows the layout and does not measure skill level.

## Key Features

- **Three-signal risk score** — `ml/risk/scorer.py` computes `0.50 x anomaly + 0.35 x sentiment + 0.15 x survey decline` and maps it to the tiers low (below 0.4), moderate (0.4), high (0.6) and crisis (0.8).
- **Behavioural anomaly detection** — `ml/anomaly/detector.py` runs an IsolationForest (100 trees) on seven normalised features (session gap, survey skip streak, session length, assignment delay, chat initiation frequency, mood trend, login-hour variance), training on synthetic data if no saved model exists.
- **Local sentiment model** — `ml/sentiment/analyzer.py` runs `distilbert-base-uncased-finetuned-sst-2-english` through a Hugging Face pipeline; a NEGATIVE label's confidence becomes the distress score and a POSITIVE label gives one minus its confidence.
- **Local speech-to-text** — `ml/speech/transcriber.py` loads OpenAI Whisper `small` and transcribes uploaded audio on a thread pool.
- **Message router with a safety bias** — `agents/orchestrator/router_logic.py` matches crisis phrases with word-boundary regexes, drops matches in a fiction context or after a negation word, and otherwise routes on career or wellbeing keywords and risk level.
- **Crisis path with counselor alert** — `agents/crisis/agent.py` uses a multi-tier `is_crisis()` gate, posts an alert to the counselor-alerts server with up to three retries, and tells the LLM to urge the student toward direct support if the alert could not be created.
- **Escalation detection** — the orchestrator forces the crisis agent if the risk tier jumps two or more tiers between turns.
- **LLM router with fallback** — `agents/llm/__init__.py` tries Ollama first with a 3-second timeout and a five-minute circuit breaker, then Groq (`llama-3.3-70b-versatile`), then a canned message. The Groq client lives in a file still named `claude_fallback.py` and the module docstring still says "OpenAI GPT".
- **Career tools** — resume upload (PyPDF2 plus spaCy, with a keyword fallback), roadmap generation, job-opening lookup, and a five-question multi-turn mock interview kept in memory.
- **RAG over curated resources** — `rag/` embeds 38 seed resources with sentence-transformers `all-MiniLM-L6-v2` and searches them in a FAISS inner-product index; resource text is stored in SQLite.
- **Counselor workflow** — alert feed (auto-refresh every 30 seconds), case notes, case resolution and anonymous notifications to students.
- **Auth and hardening** — JWT access and refresh tokens with rotation and a revoked-token table, role checks, slowapi rate limits, a CORS allow-list, an Origin check on state-changing requests (broken by the ordering bug above), and a startup check that refuses a default or short `SECRET_KEY`.

## How It Works

```
Frontend (:3000, nginx) --/api--> Backend FastAPI (:8000) --HTTP--> tool servers (:9001-9004)
                                       |                                   |
                                  PostgreSQL <-------------------------- PostgreSQL
                                       |
                       Orchestrator -> Wellbeing | Pathway | Crisis agent
                                       |
                              LLM router: Ollama -> Groq
```

**Chat turn** (`POST /wellbeing/chat`): the router restores the last 10 stored turns into the in-memory `ContextStore`; `OrchestratorAgent.process` fetches 7 days of behaviour from the student-db server, scores anomaly and sentiment, and computes the risk; `route()` picks `crisis`, `pathway` or `wellbeing`, which escalation and `is_crisis()` can override to `crisis`; the chosen agent calls the LLM router with a system prompt tuned to the risk tier; the turn is saved to `chat_messages`. If the risk score is 0.6 or higher and no unresolved alert exists for that student in the last 15 minutes, a `counselor_alerts` row is inserted.

**Mood survey** (`POST /wellbeing/survey`): three 1-10 sliders and optional free text. The backend stores the survey, scores anomaly from the latest behaviour log, sentiment from the free text and survey decline against up to three earlier surveys, then stores a `wellbeing_alerts` row at 0.4 or above and a counselor alert at 0.6 or above.

**Career roadmap** (`POST /pathway/generate-roadmap`): the Pathway agent gathers context from the job-market and RAG servers and prompts the LLM. If the LLM router returns its canned message, `_build_template_roadmap` builds a fixed 12-week plan for the role, and template weeks are filled with RAG resources.

**The "MCP servers"** in `mcp-servers/` are four small FastAPI services exposing `POST /tools/<name>` endpoints (student-db, job-market, resource-rag, counselor-alerts), called over plain HTTP by the backend. They do not implement the Model Context Protocol itself.

**Database**: tables are created at startup with `Base.metadata.create_all`, and an Alembic migration (`001_initial_schema.py`) also exists.

### Differences from NexusAI

| Area | This repo | NexusAI |
| ---- | --------- | ------- |
| Sentiment | local DistilBERT SST-2 | Groq API call |
| Speech to text | local Whisper `small` | Groq `whisper-large-v3-turbo` |
| Embeddings | sentence-transformers `all-MiniLM-L6-v2` | fastembed `bge-small-en-v1.5` |
| LLM order | Ollama (3 s timeout), then Groq | Groq, then Ollama |
| Dependencies | torch, transformers, sentence-transformers, openai-whisper | none of these (no PyTorch) |
| Docker | no memory limits; `uv.lock` copied into the build | per-service memory limits |
| Env example | lists `GROQ_API_KEY` | lists `ANTHROPIC_API_KEY` (unused) |
| `main.py` | middleware added before its class is defined (startup error) | correct order |
| Sandbox | `.codesandbox/` with setup script and task list | none |

## Results / Highlights

The repo contains no model evaluation, so I am not reporting accuracy figures. It does contain tests:

- **Backend** (`backend/tests/`, 47 test functions): password hashing and JWT claims, the risk scorer's tiers and clamping, crisis-keyword matching including the fiction and negation filters, and routing decisions.
- **Frontend** (`frontend/src/tests/`): the auth store and the radar-chart hash helper, using Vitest.
- **CI** (`.github/workflows/ci.yml`): backend tests, scorer and router tests, a frontend type-check and unit tests, and a Docker build check on push.

## Tech Stack

- **Backend:** Python 3.11, FastAPI, SQLAlchemy 2 (async) with asyncpg, Alembic, Pydantic v2, python-jose, passlib, slowapi, httpx
- **ML / NLP:** PyTorch, Hugging Face Transformers (DistilBERT), OpenAI Whisper, sentence-transformers, scikit-learn (IsolationForest), spaCy, PyPDF2, FAISS (`faiss-cpu`), aiosqlite
- **LLMs:** Ollama (`gpt-oss` model name by default), Groq (`llama-3.3-70b-versatile`)
- **Frontend:** React 18, TypeScript, Vite, Tailwind CSS, React Query, Zustand, Axios, Recharts, Vitest
- **Infra:** Docker Compose (PostgreSQL 15, backend, four tool servers, nginx frontend), GitHub Actions, uv, CodeSandbox DevBox tasks

## Getting Started

### Prerequisites
- Docker and Docker Compose for the full stack, or Python 3.11+, uv, Node.js 20 and PostgreSQL 15 to run pieces locally
- Enough disk and memory for PyTorch and the Whisper and DistilBERT downloads (the backend image installs torch)
- An Ollama server reachable at `OLLAMA_BASE_URL`; the default in `backend/src/config.py` is a private network address that will not exist on your machine
- A Groq API key for the fallback LLM

### Installation
```bash
git clone https://github.com/Danushika06/flinders_nexus_ai.git
cd flinders_nexus_ai
cp .env.example .env
# set SECRET_KEY (32+ characters), OLLAMA_BASE_URL and GROQ_API_KEY in .env
python -c "import secrets; print(secrets.token_hex(32))"
```

### Running with Docker
Fix the middleware ordering in `backend/src/main.py` first (see Status), then:
```bash
docker compose up --build
docker compose exec backend uv run python scripts/seed_demo.py   # optional demo accounts
```
The frontend is on http://localhost:3000 and the API on http://localhost:8000 (docs at `/docs`). The backend image copies only `src/`, so `docker-compose.yml` mounts `agents/`, `ml/`, `rag/` and `shared/` as volumes: run compose from the repo root.

### CodeSandbox
`.codesandbox/tasks.json` runs `.codesandbox/setup.sh` (creates `.env` from the example and sets values), starts `docker compose up --build -d`, waits for `/health`, and seeds demo accounts. It expects a `GROQ_API_KEY` environment variable in the DevBox.

### Running locally
```bash
cd backend
uv sync
uv run alembic upgrade head
uv run uvicorn src.main:app --host 0.0.0.0 --port 8000 --reload

cd ../frontend
npm install
npm run dev     # http://localhost:3000, proxies /api to localhost:8000
```
The four tool servers also need to be running (ports 9001-9004). On first start the backend builds the FAISS index from the seed list in `rag/scripts/build_index.py`.

### Tests
```bash
cd backend && uv run pytest tests/ -v
cd frontend && npm run test:unit:run
```

## Usage

Register as a student or counselor, then:

| Role | Page | What it does |
| ---- | ---- | ------------ |
| Student | `/dashboard` | mood history chart, risk gauge, behaviour signals |
| Student | `/mindbridge` | mood check-in sliders and the wellbeing chat |
| Student | `/pathway` | resume upload, roadmap, job openings, career chat |
| Counselor | `/counselor` | alert feed, case notes, resolve cases |

The dashboard falls back to hard-coded demo mood and behaviour data when the API returns none, and it reads `behavior` and `streak_days` while the backend returns `latest_behavior` and `login_streak`, so the behaviour panel currently shows the demo values.

### Backend API

| Method | Route | Role | Purpose |
| ------ | ----- | ---- | ------- |
| POST | `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout` | public / user | account and token management |
| GET | `/auth/me` | user | current user |
| POST / GET | `/students/profile`, `/students/me` | student | profile |
| GET | `/students/dashboard`, `/students/mood-history` | student | dashboard data, 30-day mood history |
| POST | `/students/behavior-log` | student | store the seven behaviour signals |
| POST | `/wellbeing/survey` | student | submit mood check-in, returns risk result |
| POST | `/wellbeing/chat` | student | orchestrated chat turn |
| POST | `/wellbeing/voice-chat` | student | audio upload, transcribe, then chat |
| GET | `/wellbeing/risk/{student_id}` | counselor | latest stored risk alert |
| POST | `/pathway/resume` | student | parse a resume into skills |
| POST | `/pathway/generate-roadmap` | student | 12-week roadmap |
| POST | `/pathway/job-openings` | student | job lookup via the job-market server |
| GET | `/pathway/mock-interview/{role}` | student | one interview question |
| POST | `/pathway/mock-interview/start`, `/pathway/mock-interview/answer` | student | multi-turn mock interview |
| GET | `/pathway/profile` | student | skill profile |
| GET | `/counselor/alerts` | counselor | alert feed (`threshold` query parameter) |
| POST | `/counselor/notes`, `/counselor/resolve` | counselor | case notes, resolve an alert |
| GET / POST | `/counselor/notifications`, `/counselor/notifications/read` | student | anonymous resolution notices |
| GET | `/health` | public | health check |

## Project Structure

```
flinders_nexus_ai/
├── backend/                  # FastAPI app: auth, students, wellbeing, pathway, counselor modules
│   ├── alembic/              # initial schema migration
│   ├── scripts/seed_demo.py  # demo accounts via the HTTP API
│   └── tests/                # auth, risk scorer, router logic tests
├── agents/                   # orchestrator, wellbeing, pathway, crisis agents, LLM router
├── ml/                       # anomaly (IsolationForest), sentiment (DistilBERT), risk scorer, speech (Whisper)
├── rag/                      # sentence-transformers embedder, FAISS indexer, retriever, SQLite store
├── mcp-servers/              # student-db, job-market (mock data), resource-rag, counselor-alerts
├── frontend/                 # React + TypeScript app
├── .codesandbox/             # CodeSandbox DevBox setup script and tasks
├── docs/NexusAI-Overview.md  # project write-up
├── docker-compose.yml
└── .github/workflows/ci.yml
```

---

## Contact

<table>
  <tr><td><b>GitHub:</b> <a href="https://github.com/Danushika06">Danushika06</a></td><td><b>LinkedIn:</b> <a href="https://www.linkedin.com/in/danushika-n-323b4628b/">danushika-n</a></td></tr>
  <tr><td colspan="2" align="center"><b>Email:</b> <a href="mailto:danushikanagarajan@gmail.com">danushikanagarajan@gmail.com</a></td></tr>
</table>

Built by **Danushika N**
