import os
from dotenv import load_dotenv
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

# Load environment variables
load_dotenv(".env.local")   # local overrides
load_dotenv()

# Resolve project root (elyaitra/)
# database.py is in backend/app/db/ -> 4 levels up to root
BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
DEFAULT_DB_PATH = os.path.join(BASE_DIR, "app.db")

env_url = os.getenv("DATABASE_URL", "").strip()
if env_url:
    if env_url.startswith("sqlite:///") and not env_url.startswith("sqlite:////"):
        # Relative sqlite path -> resolve relative to BASE_DIR (not CWD!)
        rel_path = env_url.replace("sqlite:///", "")
        DATABASE_URL = f"sqlite:///{os.path.abspath(os.path.join(BASE_DIR, rel_path))}"
    else:
        DATABASE_URL = env_url
else:
    DATABASE_URL = f"sqlite:///{DEFAULT_DB_PATH}"

print(f"DEBUG: Final DATABASE_URL is {DATABASE_URL}")

engine = create_engine(
    DATABASE_URL,
    connect_args={"check_same_thread": False, "timeout": 30},
    echo=False
)

SessionLocal = sessionmaker(
    bind=engine,
    autoflush=False,
    autocommit=False
)

Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()