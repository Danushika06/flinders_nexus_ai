#!/bin/bash
# NexusAI — CodeSandbox DevBox bootstrap
# Runs once when the DevBox starts. Creates .env and seeds the database.
set -e

echo "=== NexusAI CodeSandbox Setup ==="

# ── 1. Create .env from example if it doesn't already exist ──────────────────
if [ ! -f .env ]; then
  cp .env.example .env
  echo "[✓] .env created from .env.example"
else
  echo "[i] .env already exists — skipping copy"
fi

# ── 2. Inject a valid SECRET_KEY (required: must be >= 32 chars, non-default) ─
sed -i "s|^SECRET_KEY=.*|SECRET_KEY=nexusai-demo-codesandbox-preview-secure-key-2024|" .env
echo "[✓] SECRET_KEY set"

# ── 3. Inject GROQ_API_KEY from CodeSandbox Environment Variable ──────────────
#   In your DevBox: Settings → Environment Variables → add GROQ_API_KEY
if [ -n "${GROQ_API_KEY:-}" ]; then
  sed -i "s|^GROQ_API_KEY=.*|GROQ_API_KEY=${GROQ_API_KEY}|" .env
  echo "[✓] GROQ_API_KEY injected from environment"
else
  echo "[!] WARNING: GROQ_API_KEY is not set. Add it in DevBox Settings → Environment Variables."
fi

# ── 4. Set FRONTEND_URL to the CodeSandbox preview URL ────────────────────────
sed -i "s|^FRONTEND_URL=.*|FRONTEND_URL=https://3000-grzhf9.csb.app|" .env
echo "[✓] FRONTEND_URL set to CodeSandbox preview URL"

echo ""
echo "=== Starting Docker services ==="
