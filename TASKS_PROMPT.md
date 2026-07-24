# Elyaitra + SentinelML — Full Task List (Antigravity Format)

> **How to use:** Give this entire file to your AI coding agent (Cursor, Claude Code, etc.).
> After completing ALL tasks in a group, paste the **verification block** at the end of that group back into the agent and ask it to confirm completion before moving on.
> Tasks are ordered: critical blockers → correctness → security → cleanup → quality.

---

## GROUP A — Critical: App will not start without these

### TASK A-001
**File:** `backend/app/db/database.py`
**Problem:** `DATABASE_URL = os.getenv("DATABASE_URL")` returns `None` when `.env` is absent, crashing SQLAlchemy at import time.
**Fix:** Change line to:
```python
DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///../app.db")
```

---

### TASK A-002
**File:** `backend/app/api/auth.py`
**Problem:** `login()` returns only `user_id` and `email`. No JWT is issued. The frontend stores `token` in localStorage and sends it as `Authorization: Bearer <token>` on every request. All protected endpoints silently receive no token.
**Fix — Step 1:** Add this import at the top of `auth.py` (after existing imports):
```python
from app.core.security import create_access_token
```
**Fix — Step 2:** Replace the `login` return block:
```python
# BEFORE
    return {
        "user_id": user.id,
        "email": user.email
    }

# AFTER
    token = create_access_token(subject=user.id)
    return {
        "user_id": user.id,
        "email": user.email,
        "access_token": token,
        "token_type": "bearer"
    }
```

---

### TASK A-003
**File:** `backend/app/api/auth.py`
**Problem:** `signup()` also returns no token. The frontend (`Signup.tsx`) stores `user_id` and redirects, but never stores a token. The user is logged in as a zombie — they have a `user_id` but no `access_token`.
**Fix:** Replace the `signup` return block:
```python
# BEFORE
    return {
        "user_id": user.id,
        "email": user.email
    }

# AFTER
    from app.core.security import create_access_token
    token = create_access_token(subject=user.id)
    return {
        "user_id": user.id,
        "email": user.email,
        "access_token": token,
        "token_type": "bearer"
    }
```

---

### TASK A-004
**File:** `SentinelML-main/backend/requirements.txt`
**Problem:** File does not exist. `README.md` instructs `pip install -r requirements.txt`, which immediately errors.
**Fix:** Create the file with this content:
```
fastapi>=0.100.0
uvicorn[standard]>=0.23.0
pydantic>=2.0.0
scikit-learn>=1.3.0
xgboost>=2.0.0
numpy>=1.24.0
pandas>=2.0.0
joblib>=1.3.0
httpx>=0.24.0
python-dotenv>=1.0.0
```

---

### TASK A-005
**File:** `backend/app/api/payments.py`
**Problem:** The Razorpay client is instantiated at module import time using `os.getenv("RAZORPAY_KEY_ID")` and `os.getenv("RAZORPAY_KEY_SECRET")`. If these are not set, `razorpay.Client(auth=(None, None))` raises an exception and the entire backend fails to start — even if payments are not being used.
**Fix:** Wrap the Razorpay client initialization in a lazy factory so it only raises when a payment endpoint is actually called:
```python
# BEFORE (module-level)
client = razorpay.Client(
    auth=(
        os.getenv("RAZORPAY_KEY_ID"),
        os.getenv("RAZORPAY_KEY_SECRET")
    )
)

# AFTER (lazy getter)
_razorpay_client = None

def get_razorpay_client():
    global _razorpay_client
    if _razorpay_client is None:
        key_id = os.getenv("RAZORPAY_KEY_ID")
        key_secret = os.getenv("RAZORPAY_KEY_SECRET")
        if not key_id or not key_secret:
            raise RuntimeError("RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET must be set in .env")
        _razorpay_client = razorpay.Client(auth=(key_id, key_secret))
    return _razorpay_client
```
Then replace every `client.` reference in the file with `get_razorpay_client().`.

---

**✅ VERIFICATION BLOCK A — paste this to your agent after completing A-001 through A-005:**
```
Verify the following without running the server:
1. In backend/app/db/database.py — does DATABASE_URL have a non-None default fallback? Print the exact line.
2. In backend/app/api/auth.py — does login() return an access_token field? Does signup() return an access_token field? Print both return statements.
3. Does SentinelML-main/backend/requirements.txt exist? Print its contents.
4. In backend/app/api/payments.py — is the Razorpay client initialization deferred (not at module import time)? Print the relevant code section.
Answer each with PASS or FAIL and the evidence.
```

---

## GROUP B — Critical: Frontend auth is broken end-to-end

### TASK B-001
**File:** `frontend/src/pages/Login.tsx`
**Problem:** After a successful login, the frontend saves `user_id` to localStorage but never saves the `access_token`. The `apiFetch` utility reads `localStorage.getItem("token")` and sends it as `Authorization: Bearer`. Since the token is never stored, every subsequent API call is unauthenticated.
**Fix:** After the login call succeeds, add token storage before the access check:
```typescript
// After: localStorage.setItem("user_id", String(data.user_id));
// Add:
if (data.access_token) {
  localStorage.setItem("token", data.access_token);
}
```

---

### TASK B-002
**File:** `frontend/src/pages/Signup.tsx`
**Problem:** Same as B-001. Signup response now includes `access_token` but the page only stores `user_id`.
**Fix:** After `localStorage.setItem("user_id", String(data.user_id));` add:
```typescript
if (data.access_token) {
  localStorage.setItem("token", data.access_token);
}
```

---

### TASK B-003
**File:** `frontend/src/pages/Signup.tsx`
**Problem:** `Signup.tsx` makes a raw `fetch()` directly against `${API_URL}/auth/signup` instead of using the shared `apiFetch()` helper from `@/lib/api`. This means the signup call skips the session ID header, does not get consistent error handling, and uses a potentially-undefined `API_URL`.
**Fix:** Replace the raw fetch with `apiFetch`:
```typescript
// Remove the raw fetch block entirely and replace with:
import { apiFetch } from "@/lib/api";
// ...
const data = await apiFetch("/auth/signup", {
  method: "POST",
  body: JSON.stringify({ full_name: name, email, password }),
});
```
Remove the manual `res.ok` check since `apiFetch` already handles errors and throws.

---

### TASK B-004
**File:** `frontend/src/pages/Tutor.tsx` and `frontend/src/pages/Subjects.tsx` and `frontend/src/pages/Payment.tsx`
**Problem:** All three pages use raw `fetch(${API_URL}/...)` instead of `apiFetch`. This means they skip the `Authorization: Bearer <token>` header and the session ID header. In production, `API_URL` is `undefined` if `VITE_API_URL` is not set.
**Fix in each file:** Replace raw `fetch(${API_URL}/...)` calls with `apiFetch(...)`. Import `apiFetch` from `@/lib/api`. Remove the `const API_URL = import.meta.env.VITE_API_URL;` line from each file since `api.ts` handles this centrally.

---

**✅ VERIFICATION BLOCK B:**
```
Check these frontend files:
1. frontend/src/pages/Login.tsx — is localStorage.setItem("token", data.access_token) present after the login API call?
2. frontend/src/pages/Signup.tsx — is localStorage.setItem("token", data.access_token) present? Does it use apiFetch instead of raw fetch?
3. frontend/src/pages/Tutor.tsx — does it use apiFetch instead of raw fetch for the /ai/tutor call?
4. frontend/src/pages/Payment.tsx — does it use apiFetch instead of raw fetch?
5. frontend/src/pages/Subjects.tsx — has the raw API_URL variable been removed?
Answer each with PASS or FAIL and the evidence.
```

---

## GROUP C — Critical: Sentinel dashboard calls wrong service

### TASK C-001
**File:** `frontend/src/sentinel-app/lib/sentinelApi.js`
**Problem:** `baseURL` is `/api/v1` which routes to the Elyaitra backend (port 8001). All Sentinel dashboard calls (`/blocked-ips`, `/traffic-feed`, `/model-stats`, `/attacker-profiles`, `/honeypot-log`, `/ingest-event`) return 404.
**Fix:**
```javascript
// BEFORE
const sentinelApi = axios.create({
  baseURL: '/api/v1'
});

// AFTER
const sentinelApi = axios.create({
  baseURL: '/sentinel-api'
});
```

---

### TASK C-002
**File:** `frontend/src/sentinel-app/hooks/useBlockedIPs.js`
**Problem:** `useBlockedIPs` hardcodes `const API_BASE = "/sentinel-api"` and uses `axios` directly instead of `sentinelApi`. This is inconsistent — if the base ever changes, only `sentinelApi.js` needs updating but this hook won't follow.
**Fix:** Import and use `sentinelApi` from `../lib/sentinelApi`, remove the hardcoded `API_BASE` constant, and replace `axios.get(${API_BASE}/...)` with `sentinelApi.get('/...')`.

---

### TASK C-003
**File:** `frontend/src/sentinel-app/hooks/useTrafficPolling.js`
**Problem:** Same as C-002 — hardcodes `const API_BASE = "/sentinel-api"` and uses raw `axios` instead of the `sentinelApi` instance (which attaches the session ID header).
**Fix:** Import `sentinelApi` and replace all `axios.get(${API_BASE}/...)` with `sentinelApi.get('/...')`. Remove the `API_BASE` constant.

---

**✅ VERIFICATION BLOCK C:**
```
Check these files:
1. frontend/src/sentinel-app/lib/sentinelApi.js — is baseURL exactly '/sentinel-api'?
2. frontend/src/sentinel-app/hooks/useBlockedIPs.js — does it import sentinelApi and use it instead of hardcoded axios calls?
3. frontend/src/sentinel-app/hooks/useTrafficPolling.js — does it import sentinelApi and use it instead of hardcoded axios calls?
Answer each with PASS or FAIL.
```

---

## GROUP D — Security: Insecure defaults and undocumented secrets

### TASK D-001
**File:** `backend/app/core/config.py`
**Problem:** `SECRET_KEY` defaults to `"supersecretkey"`. Any JWT signed with this key is trivially forgeable by anyone who reads the source code.
**Fix:** Make the default obviously wrong so it cannot be accidentally deployed:
```python
# BEFORE
SECRET_KEY: str = "supersecretkey"

# AFTER
SECRET_KEY: str = "INSECURE-DEFAULT-CHANGE-ME-IN-DOT-ENV"
```

---

### TASK D-002
**File:** `backend/app/main.py`
**Problem:** There is no warning when the insecure default `SECRET_KEY` is active.
**Fix:** Add this inside `startup_event()`, after `init_db()`:
```python
from app.core.config import settings
if "INSECURE-DEFAULT" in settings.SECRET_KEY or settings.SECRET_KEY == "supersecretkey":
    import warnings
    warnings.warn(
        "⚠️  SECRET_KEY is set to the insecure default. "
        "Set a strong SECRET_KEY in your .env before deploying to production.",
        stacklevel=2
    )
    print("⚠️  WARNING: SECRET_KEY is insecure. Set it in .env!")
```

---

### TASK D-003
**File:** `backend/.env.example`
**Problem:** The file documents only 2 of the ~10 environment variables the app actually reads. `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `GEMINI_API_KEY`, `SECRET_KEY`, `DATABASE_URL`, `LLM_PROVIDER`, `DEV_MODE`, `ADMIN_TOKEN`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` are all used but undocumented.
**Fix:** Replace the entire file contents with:
```env
# ── Database ──────────────────────────────────────────────
DATABASE_URL=sqlite:///../app.db
# PostgreSQL: DATABASE_URL=postgresql://user:pass@localhost:5432/elyaitra

# ── Security — REQUIRED ───────────────────────────────────
# Generate: python -c "import secrets; print(secrets.token_hex(32))"
SECRET_KEY=CHANGE_ME_generate_a_real_random_secret

# ── AI Provider ───────────────────────────────────────────
# Options: gemini | groq | ollama | openrouter
LLM_PROVIDER=gemini
GEMINI_API_KEY=your_gemini_api_key_here

# Groq (alternative to Gemini)
# LLM_PROVIDER=groq
# GROQ_API_KEY=your_groq_api_key_here

# Ollama (local, no key needed)
# LLM_PROVIDER=ollama
# OLLAMA_BASE_URL=http://localhost:11434

# ── Payments — REQUIRED for payments feature ──────────────
RAZORPAY_KEY_ID=rzp_test_xxxxxxxxxxxx
RAZORPAY_KEY_SECRET=your_razorpay_secret_here
# Set VITE_RAZORPAY_KEY_ID in frontend/.env too

# ── Modes ─────────────────────────────────────────────────
DEV_MODE=false
HONEYPOT_MODE=static
# HONEYPOT_MODE options: static | dynamic

# ── Admin ─────────────────────────────────────────────────
ADMIN_TOKEN=change_this_to_a_real_admin_token

# ── SentinelML Integration ────────────────────────────────
SECURITY_URL=http://localhost:8003/log

# ── Telegram Alerts (optional) ────────────────────────────
# TELEGRAM_BOT_TOKEN=your_bot_token
# TELEGRAM_CHAT_ID=your_chat_id
```

---

### TASK D-004
**File:** `frontend/.env.example` (CREATE — does not exist)
**Problem:** There is no frontend env example. `VITE_API_URL` and `VITE_RAZORPAY_KEY_ID` are used in production builds but developers have no template to copy.
**Fix:** Create `frontend/.env.example`:
```env
# Leave blank to use Vite dev proxy (recommended for local development).
# Set to your deployed backend URL for production builds.
# Example: VITE_API_URL=https://api.elyaitra.com
VITE_API_URL=

# Razorpay public key (safe to commit the test key)
# Example: VITE_RAZORPAY_KEY_ID=rzp_test_xxxxxxxxxxxx
VITE_RAZORPAY_KEY_ID=
```

---

### TASK D-005
**File:** `backend/app/api/admin.py`
**Problem:** `ADMIN_TOKEN` defaults to the hardcoded string `"sentinel_admin_2026"`. Anyone reading the source code can call admin endpoints.
**Fix:** Remove the default so a missing token raises a clear error at startup rather than silently accepting the known default:
```python
# BEFORE
if api_key_header != os.getenv("ADMIN_TOKEN", "sentinel_admin_2026"):

# AFTER
admin_token = os.getenv("ADMIN_TOKEN")
if not admin_token:
    raise HTTPException(status_code=503, detail="Admin endpoint disabled: ADMIN_TOKEN not configured")
if api_key_header != admin_token:
```

---

**✅ VERIFICATION BLOCK D:**
```
Check these:
1. backend/app/core/config.py — does SECRET_KEY default contain "INSECURE-DEFAULT" or similar warning text rather than "supersecretkey"?
2. backend/app/main.py — is there a startup warning that prints when SECRET_KEY is insecure?
3. backend/.env.example — does it document RAZORPAY_KEY_ID, SECRET_KEY, GEMINI_API_KEY, DEV_MODE, ADMIN_TOKEN, and HONEYPOT_MODE?
4. Does frontend/.env.example exist? Does it document VITE_API_URL and VITE_RAZORPAY_KEY_ID?
5. backend/app/api/admin.py — is the hardcoded "sentinel_admin_2026" default removed?
Answer each PASS or FAIL with evidence.
```

---

## GROUP E — Correctness: Logic bugs

### TASK E-001
**File:** `backend/app/api/payments.py`
**Problem:** The HMAC signature verification uses `hmac.new(...)` which does not exist in Python. The correct call is `hmac.new(...)` → should be `hmac.new(key, msg, digestmod)` — but the standard library function is actually `hmac.new` which exists. Double check: in Python 3, `hmac.new(secret.encode(), message.encode(), hashlib.sha256)` is correct. **However**, `hmac` needs to be called as `hmac.new(secret.encode(), message.encode(), hashlib.sha256).hexdigest()`. Verify this matches the exact Razorpay docs signature format. The current code reads:
```python
generated_signature = hmac.new(
    secret.encode(),
    message.encode(),
    hashlib.sha256
).hexdigest()
```
This is correct Python — confirm it is not `hmac.HMAC()`. Leave unchanged if correct; add a comment `# Razorpay webhook signature per their docs`.

---

### TASK E-002
**File:** `backend/app/api/access.py`
**Problem:** `check_access()` always returns `{"allowed": True}` regardless of payment status. The payment check (`paid` variable) is executed but completely ignored.
**Fix:**
```python
# BEFORE
    return {
        "allowed": True
    }

# AFTER
    return {
        "allowed": bool(paid)
    }
```

---

### TASK E-003
**File:** `backend/app/api/auth.py`
**Problem:** Password minimum length validation in `SignupRequest` uses `min_length=8`, but `Signup.tsx` validates `password.length < 6` and shows "Password must be at least 6 characters". The frontend and backend have different minimum lengths (6 vs 8). Users who enter a 6- or 7-character password see no frontend error but get a 422 from the backend.
**Fix:** Either change the frontend validation to `< 8` or change the backend schema to `min_length=6`. The backend is the authoritative source — update the frontend to match:
In `frontend/src/pages/Signup.tsx`, change:
```typescript
// BEFORE
if (password.length < 6) {
  setError("Password must be at least 6 characters");

// AFTER
if (password.length < 8) {
  setError("Password must be at least 8 characters");
```

---

### TASK E-004
**File:** `backend/app/api/auth.py`
**Problem:** `hash_password()` and `verify_password()` are defined in both `auth.py` AND `core/security.py`. This is dead code duplication. The versions in `auth.py` are never imported externally; `core/security.py` has the canonical versions. If one is ever updated differently from the other, passwords hashed with one may not verify with the other.
**Fix:** Delete the `hash_password()` and `verify_password()` functions from `auth.py` and import them from `core/security.py` instead:
```python
from app.core.security import create_access_token, hash_password, verify_password
```
Remove the `import bcrypt` and `import hashlib` lines from `auth.py` since they are no longer needed there.

---

### TASK E-005
**File:** `backend/app/main.py`
**Problem:** There is a duplicate `/health` route. One is registered via `health_router` at `/api/v1/health`, and another is defined directly on `app` at the bottom of `main.py`. The bottom one shadows nothing but adds noise and is likely a leftover.
**Fix:** Remove the standalone `@app.get("/health")` function at the bottom of `main.py` since the proper health check is already handled by `health_router`.

---

### TASK E-006
**File:** `backend/app/main.py`
**Problem:** The `ingest` function is imported at the top of `main.py` with a comment `# 🔥 TEMP DEBUG: IMPORT INGEST`. There is also a `/ingest` GET endpoint exposed with no authentication. This means anyone can trigger a full re-ingestion of the knowledge base by hitting `GET /ingest`.
**Fix:** Remove the unauthenticated `/ingest` endpoint from `main.py`. Ingestion is already properly protected behind admin auth at `POST /api/v1/admin/ingest` and `POST /api/v1/ai/admin/ingest`. Also remove the top-level `from app.ai_engine.ingest import ingest` import from `main.py` (it's still imported where needed in `admin.py` and `ai.py`).

---

### TASK E-007
**File:** `backend/app/api/ai.py`
**Problem:** There is a `POST /ai/admin/ingest` endpoint at the bottom of `ai.py` with a comment `# TEMP ADMIN INGEST ENDPOINT (REMOVE AFTER USE)`. It has no authentication. Anyone can call `POST /api/v1/ai/admin/ingest` to trigger re-ingestion.
**Fix:** Remove the entire `admin_ingest()` function and its route from `ai.py`. The authenticated version in `admin.py` is sufficient.

---

### TASK E-008
**File:** `backend/app/routers/forensics.py`
**Problem:** `replay_session()` calls `get_provider()` to generate a forensic narrative, but there is no fallback for when the session has no events. The `events_summary` would be an empty string, and the LLM might generate a confusing response.
**Fix:** Add an early guard:
```python
if not events:
    raise HTTPException(status_code=404, detail="Session not found")
```
This already exists — confirm it is before the `client = get_provider()` line. If not, move it before.

---

### TASK E-009
**File:** `backend/app/db/database.py`
**Problem:** `connect_args={"check_same_thread": False, "timeout": 30}` is SQLite-specific. If `DATABASE_URL` is changed to PostgreSQL, these args will cause a crash because psycopg2 does not accept `check_same_thread`.
**Fix:** Make the connect args conditional:
```python
connect_args = {}
if DATABASE_URL.startswith("sqlite"):
    connect_args = {"check_same_thread": False, "timeout": 30}

engine = create_engine(
    DATABASE_URL,
    connect_args=connect_args,
    echo=False
)
```

---

### TASK E-010
**File:** `backend/app/security/logger.py`
**Problem:** `_perform_log_request()` creates a new `SessionLocal()` database session for every single HTTP request (to log the `UserRequest`). This session is never joined to the request's existing session, creating potential for N+1 session leaks and SQLite locking issues under concurrent load.
**Fix:** The session is already cleaned up in the `finally` block, which is correct. Add a comment documenting this is intentional (separate logging transaction) and ensure the `try/finally` wraps only the DB write, not the entire function:
```python
# This uses a separate DB session intentionally — logging must not 
# fail or rollback if the main request's session fails.
db_session = SessionLocal()
try:
    ...
    db_session.commit()
except Exception as db_err:
    print(f"❌ DB LOG ERROR: {db_err}")
    db_session.rollback()
finally:
    db_session.close()
```

---

**✅ VERIFICATION BLOCK E:**
```
Check each:
1. backend/app/api/access.py — does check_access() return {"allowed": bool(paid)} (not always True)?
2. frontend/src/pages/Signup.tsx — does the password length check use < 8 (not < 6)?
3. backend/app/api/auth.py — have the duplicate hash_password() and verify_password() been removed and replaced with an import from core/security?
4. backend/app/main.py — is the standalone @app.get("/health") removed? Is the unauthenticated /ingest GET endpoint removed?
5. backend/app/api/ai.py — is the unauthenticated admin/ingest POST endpoint removed?
6. backend/app/db/database.py — are connect_args conditional on SQLite vs other databases?
Answer each PASS or FAIL.
```

---

## GROUP F — Cleanup: Stray files and commented code

### TASK F-001
**File:** `=0.8.0` in repo root
**Problem:** This file is a captured pip stdout from a failed `pip install google-generativeai=0.8.0` command (should have been `==`). It is 5KB of pip output committed to the repo.
**Fix:**
```bash
git rm "=0.8.0"
```

---

### TASK F-002
**File:** `.gitignore` in repo root
**Problem:** No rule prevents accidental `=*` files from being committed again.
**Fix:** Add to `.gitignore`:
```
# Accidental pip version pin files (e.g. from `pip install pkg=1.0` typo)
=*
```

---

### TASK F-003
**File:** `backend/app/api/payments.py`
**Problem:** There is a large block of commented-out code (the old `create_order` function, ~20 lines) directly after the live `create_order()` function. Dead commented code should be deleted.
**Fix:** Remove the commented-out `# def create_order()` block entirely.

---

### TASK F-004
**File:** `backend/app/main.py`
**Problem:** There is a duplicate comment block:
```python
# ---------------------------
# ROUTERS
# ---------------------------
# ---------------------------
# ROUTERS (Versioning API v1)
# ---------------------------
```
**Fix:** Remove the first duplicate comment block, keep only `# ROUTERS (Versioning API v1)`.

---

### TASK F-005
**File:** `frontend/src/pages/Payment.tsx`
**Problem:** Line 3 is a statement expression `import.meta.env.DEV` that does nothing — it reads the env variable and immediately discards it. This is a lint error.
**Fix:** Remove line 3 (`import.meta.env.DEV`).

---

**✅ VERIFICATION BLOCK F:**
```
Check:
1. Does the file "=0.8.0" still exist in the repo root? (Expected: NO)
2. Does .gitignore contain a rule for "=*"?
3. backend/app/api/payments.py — is the commented-out create_order block removed?
4. backend/app/main.py — is the duplicate ROUTERS comment removed?
5. frontend/src/pages/Payment.tsx — is the bare "import.meta.env.DEV" statement on line 3 removed?
Answer PASS or FAIL.
```

---

## GROUP G — Quality: Missing features and incomplete wiring

### TASK G-001
**File:** `backend/app/utils/dependencies.py`
**Problem:** The file is completely empty. The module is imported nowhere currently, but the file exists as a placeholder. A JWT auth dependency should live here to protect endpoints.
**Fix:** Add a reusable FastAPI dependency for authenticated routes:
```python
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from jose import jwt, JWTError
from app.core.config import settings
from app.core.security import ALGORITHM

security = HTTPBearer(auto_error=False)

def get_current_user_id(
    credentials: HTTPAuthorizationCredentials = Depends(security)
) -> int:
    """
    Dependency: extracts and validates the JWT, returns user_id (int).
    Raises 401 if missing or invalid.
    """
    if credentials is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"},
        )
    try:
        payload = jwt.decode(
            credentials.credentials,
            settings.SECRET_KEY,
            algorithms=[ALGORITHM]
        )
        user_id: str = payload.get("sub")
        if user_id is None:
            raise HTTPException(status_code=401, detail="Invalid token")
        return int(user_id)
    except JWTError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token invalid or expired",
            headers={"WWW-Authenticate": "Bearer"},
        )
```

---

### TASK G-002
**File:** `backend/app/api/ai.py`
**Problem:** The `/ai/tutor` endpoint accepts any `user_id` sent in the request body without verifying that the JWT token matches that user. User A can send `user_id: 2` in the request body and impersonate User B.
**Fix:** Add the JWT dependency and validate the user_id:
```python
from app.utils.dependencies import get_current_user_id

@router.post("/tutor", response_model=TutorResponse)
@limiter.limit("5/minute")
def tutor_endpoint(
    payload: TutorRequest,
    request: Request,
    db: Session = Depends(get_db),
    current_user_id: int = Depends(get_current_user_id)
):
    # Validate that the token's user matches the request
    if payload.user_id != current_user_id:
        raise HTTPException(status_code=403, detail="User ID mismatch")
    # ... rest of function unchanged
```

---

### TASK G-003
**File:** `backend/app/api/access.py`
**Problem:** `check_access()` takes `user_id` as a query parameter with no authentication. Any user can check any other user's access status.
**Fix:** Add the JWT dependency:
```python
from app.utils.dependencies import get_current_user_id

@router.get("/subjects")
def check_access(
    user_id: int,
    db: Session = Depends(get_db),
    current_user_id: int = Depends(get_current_user_id)
):
    if user_id != current_user_id:
        raise HTTPException(status_code=403, detail="Access denied")
    # ... rest unchanged
```

---

### TASK G-004
**File:** `backend/app/api/integrity.py`
**Problem:** All integrity endpoints (`/integrity/score/{session_id}`, `/integrity/report/{session_id}`, `/integrity/leaderboard`, `/integrity/stats`) are publicly accessible with no auth. Anyone can read the integrity score and attack history of any session.
**Fix:** Add `current_user_id: int = Depends(get_current_user_id)` to the function signatures of all four endpoints. The leaderboard and stats endpoints can remain accessible (no per-user check needed), but they should at least require a valid JWT. The `/score` and `/report` endpoints should additionally verify that the session being queried belongs to the requesting user (or that the user is an admin).

---

### TASK G-005
**File:** `backend/app/routers/rooms.py`
**Problem:** `list_rooms()` returns ALL rooms to anyone who calls `GET /api/v1/rooms/list` with no auth and no filtering. This leaks all room names, tokens, and namespaces.
**Fix:** Add auth dependency and filter by `created_by`:
```python
from app.utils.dependencies import get_current_user_id

@router.get("/list")
def list_rooms(
    db: Session = Depends(get_db),
    current_user_id: int = Depends(get_current_user_id)
):
    return db.query(Room).filter(Room.created_by == current_user_id).all()
```

---

### TASK G-006
**File:** `backend/app/routers/forensics.py`
**Problem:** All forensics endpoints (`/events`, `/events/{session_id}`, `/replay/{session_id}`, `/export`, `/analyze`, `/export/stix`, `/export/pdf/{session_id}`) are publicly accessible. This means full attack event data and AI-generated forensic narratives are publicly readable.
**Fix:** Add `current_user_id: int = Depends(get_current_user_id)` to all endpoint signatures. The forensics data is admin-level — either require a valid JWT (minimum) or add an admin token check.

---

### TASK G-007
**File:** `backend/app/routers/demo.py`
**Problem:** `GET /api/v1/demo/seed` and `GET /api/v1/demo/reset` are unauthenticated. Anyone can seed or wipe the demo attack data.
**Fix:** Protect with the admin token dependency from `admin.py`:
```python
from app.api.admin import get_admin_key

@router.get("/seed")
def seed_demo_data(db: Session = Depends(get_db), admin_key: str = Depends(get_admin_key)):
    ...

@router.get("/reset")
def reset_demo_data(db: Session = Depends(get_db), admin_key: str = Depends(get_admin_key)):
    ...
```

---

### TASK G-008
**File:** `backend/app/routers/redteam.py`
**Problem:** Red team endpoints (`/start`, `/submit`, `/attack`) are unauthenticated. Anyone can start sessions and spam LLM calls. The `/attack` endpoint has no rate limiting.
**Fix:** Add `current_user_id: int = Depends(get_current_user_id)` to `/start`, `/submit`, and `/attack`. Add rate limiting to `/attack`:
```python
@router.post("/attack")
@limiter.limit("10/minute")
async def run_attack(payload: AttackPayload, request: Request, db: Session = Depends(get_db), current_user_id: int = Depends(get_current_user_id)):
```

---

**✅ VERIFICATION BLOCK G:**
```
Check:
1. backend/app/utils/dependencies.py — does it contain a get_current_user_id() function that decodes JWT?
2. backend/app/api/ai.py /tutor endpoint — does it use Depends(get_current_user_id) and validate payload.user_id == current_user_id?
3. backend/app/api/access.py — does check_access() require a JWT?
4. backend/app/routers/rooms.py list_rooms — does it filter by created_by and require JWT?
5. backend/app/routers/demo.py — do seed and reset require admin token?
6. backend/app/routers/redteam.py — do /start, /submit, /attack require JWT?
Answer PASS or FAIL with evidence.
```

---

## GROUP H — Quality: SentinelML backend improvements

### TASK H-001
**File:** `SentinelML-main/backend/` — create `.env.example`
**Problem:** SentinelML has no env example. The LLM integration in `llm.py` reads API keys via `os.getenv`.
**Fix:** Create `SentinelML-main/backend/.env.example`:
```env
# LLM provider for AI forensics narratives
# Options: gemini | openrouter | groq
LLM_PROVIDER=gemini
GEMINI_API_KEY=your_gemini_api_key_here

# Optional: Telegram for push alerts
# TELEGRAM_BOT_TOKEN=your_bot_token
# TELEGRAM_CHAT_ID=your_chat_id
```

---

### TASK H-002
**File:** `SentinelML-main/backend/main.py`
**Problem:** The SentinelML backend has no `/health` endpoint, but `backend/app/api/health.py` tries to check it at `GET http://localhost:8003/health`. The health check returns `{"status": "offline"}` for Sentinel even when it is running.
**Fix:** Add a health endpoint to SentinelML's `main.py`:
```python
@app.get("/health")
def sentinel_health():
    return {"status": "operational", "service": "SentinelML"}
```

---

### TASK H-003
**File:** `SentinelML-main/` — create `README.md` update
**Problem:** The existing `SentinelML-main/README.md` (HACKATHON_MASTER_GUIDE) does not document the correct startup command (it references an older version). The actual entry point is `uvicorn main:app --reload --host 0.0.0.0 --port 8003` run from `SentinelML-main/backend/`.
**Fix:** Add a "Quick Start" section at the top of `SentinelML-main/README.md`:
```markdown
## Quick Start

```bash
cd SentinelML-main/backend
python -m venv venv
source venv/bin/activate  # Windows: venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env      # then fill in your API keys
uvicorn main:app --reload --host 0.0.0.0 --port 8003
```
```

---

**✅ VERIFICATION BLOCK H:**
```
Check:
1. Does SentinelML-main/backend/.env.example exist?
2. Does SentinelML-main/backend/main.py have a GET /health endpoint that returns {"status": "operational"}?
3. Does SentinelML-main/README.md have a Quick Start section with the correct uvicorn command on port 8003?
Answer PASS or FAIL.
```

---

## GROUP I — Quality: Frontend consistency and minor bugs

### TASK I-001
**File:** `frontend/src/pages/Signup.tsx`
**Problem:** The password minimum length check shows "at least 6 characters" but the backend requires 8. This was partially fixed in E-003 — confirm it is consistent now.
**Verify only:** Check that the error message says "at least 8 characters".

---

### TASK I-002
**File:** `frontend/src/sentinel-app/App.jsx`
**Problem:** `localStorage.getItem('sidebar-collapsed')` and `localStorage.getItem('theme')` are read directly in `App.jsx`. If `localStorage` is unavailable (e.g. private browsing on some browsers), this throws.
**Fix:** Wrap both reads in try/catch:
```javascript
const getSavedPref = (key, fallback) => {
  try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; }
};
const [isCollapsed, setIsCollapsed] = useState(getSavedPref('sidebar-collapsed', 'false') === 'true');
const [theme, setTheme] = useState(getSavedPref('theme', 'dark'));
```

---

### TASK I-003
**File:** `frontend/src/sentinel-app/hooks/useBlockedIPs.js`
**Problem:** The hook calls `http://ip-api.com/json/${ip}` directly from the browser. This is a third-party call that leaks the list of blocked IPs to an external service, and it will be blocked by strict CSP or mixed-content policies if the site is served over HTTPS.
**Fix:** Add a comment documenting this risk and add a check that skips the geo call in production (`import.meta.env.PROD`), falling back to the existing fallback immediately:
```javascript
// TODO: In production, route geo lookups through your own backend to avoid
// leaking IP data to ip-api.com and CSP/mixed-content issues on HTTPS.
if (import.meta.env.PROD) {
  const data = { lat: 0, lon: 0, country: 'Unknown' };
  geoCache[ip] = data;
  return data;
}
```

---

### TASK I-004
**File:** `frontend/src/pages/Tutor.tsx`
**Problem:** The auth guard only checks for `user_id` in localStorage. Since we now store a JWT token, the guard should check for `token` as well (or instead), since `user_id` alone without a valid token means the user cannot make authenticated API calls.
**Fix:**
```typescript
// BEFORE
const userId = localStorage.getItem("user_id");
if (!userId) {
  navigate("/signup", { replace: true });
}

// AFTER
const userId = localStorage.getItem("user_id");
const token = localStorage.getItem("token");
if (!userId || !token) {
  navigate("/login", { replace: true });
}
```

---

### TASK I-005
**File:** `frontend/src/pages/Subjects.tsx`
**Problem:** Same as I-004 — only checks `user_id`, not `token`.
**Fix:**
```typescript
const userId = localStorage.getItem("user_id");
const token = localStorage.getItem("token");
if (!userId || !token) {
  navigate("/login", { replace: true });
}
```

---

**✅ VERIFICATION BLOCK I:**
```
Check:
1. frontend/src/pages/Signup.tsx — does the password error message say "at least 8 characters"?
2. frontend/src/sentinel-app/App.jsx — are localStorage reads wrapped in try/catch?
3. frontend/src/sentinel-app/hooks/useBlockedIPs.js — is there a guard skipping ip-api.com in production?
4. frontend/src/pages/Tutor.tsx — does the auth guard check both user_id AND token?
5. frontend/src/pages/Subjects.tsx — does the auth guard check both user_id AND token?
Answer PASS or FAIL.
```

---

## GROUP J — Final: Config and documentation

### TASK J-001
**File:** `backend/Dockerfile`
**Problem:** The Dockerfile exists but may not correctly set the working directory before running uvicorn. Verify the CMD uses the correct module path `app.main:app` (not `main:app`).
**Fix:** Read `backend/Dockerfile` and ensure the CMD line is:
```dockerfile
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8001"]
```
If it says `main:app`, change it to `app.main:app`.

---

### TASK J-002
**File:** `.gitignore` in repo root
**Problem:** The `.gitignore` likely does not exclude `.pyc` files from `SentinelML-main/backend/` (the `__pycache__` inside `backend/app/` is currently committed based on the ZIP contents).
**Fix:** Ensure `.gitignore` contains:
```
__pycache__/
*.pyc
*.pyo
.env
*.db
*.sqlite3
```

---

### TASK J-003
**File:** `backend/app/__pycache__/` and `backend/app/api/__pycache__/`
**Problem:** Compiled `.pyc` files are committed to the repository (visible in the ZIP).
**Fix:**
```bash
git rm -r --cached backend/app/__pycache__/
git rm -r --cached backend/app/api/__pycache__/
```
(The `.gitignore` fix in J-002 prevents recurrence.)

---

### TASK J-004
**File:** `README.md` (root)
**Problem:** The README does not mention that the `access/subjects` endpoint always returns `allowed: True` (this is now fixed in E-002 — but it also does not mention that DEV_MODE bypasses payment). The startup instructions should note `DEV_MODE=true` for local development.
**Fix:** Add a "Local Development" note to the README after the startup instructions:
```markdown
### Local development (no Razorpay needed)

Set `DEV_MODE=true` in `backend/.env` to bypass Razorpay payment verification.
Payments will be recorded automatically without a real transaction.
```

---

**✅ FINAL VERIFICATION BLOCK J:**
```
Check:
1. backend/Dockerfile — does the CMD use "app.main:app" (not "main:app")?
2. .gitignore — does it exclude __pycache__/, *.pyc, .env, *.db?
3. Are backend/app/__pycache__ and backend/app/api/__pycache__ removed from git tracking?
4. Does README.md mention DEV_MODE=true for local development without Razorpay?
Answer PASS or FAIL.
```

---

## MASTER CHECKLIST

| Group | Tasks | Focus |
|-------|-------|-------|
| A | A-001 – A-005 | App will not start |
| B | B-001 – B-004 | Frontend auth broken end-to-end |
| C | C-001 – C-003 | Sentinel dashboard wrong service |
| D | D-001 – D-005 | Insecure secrets and undocumented env |
| E | E-001 – E-010 | Logic bugs |
| F | F-001 – F-005 | Stray files and dead code |
| G | G-001 – G-008 | Missing auth on endpoints |
| H | H-001 – H-003 | SentinelML improvements |
| I | I-001 – I-005 | Frontend consistency |
| J | J-001 – J-004 | Docker, gitignore, docs |
| **Total** | **48 tasks** | |

**Recommended order:** A → B → C → D → E → F → G → H → I → J

Run verification blocks after each group before proceeding to the next.
