from fastapi import APIRouter, HTTPException, Security, Depends
from fastapi.security import APIKeyHeader
import os
from app.ai_engine.ingest import ingest

API_KEY_NAME = "X-Admin-Token"
api_key_header = APIKeyHeader(name=API_KEY_NAME, auto_error=False)

def get_admin_key(api_key_header: str = Security(api_key_header)):
    if not api_key_header:
        raise HTTPException(status_code=403, detail="Admin token missing")
    admin_token = os.getenv("ADMIN_TOKEN")
    if not admin_token:
        raise HTTPException(status_code=500, detail="ADMIN_TOKEN not configured on server")
    if api_key_header != admin_token:
        raise HTTPException(status_code=403, detail="Invalid admin token")
    return api_key_header

router = APIRouter(prefix="/admin", tags=["Admin"])

@router.post("/ingest")
def run_ingest(admin_key: str = Depends(get_admin_key)):
    try:
        ingest()
        return {"status": "ok", "message": "Ingestion completed"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
