from fastapi import APIRouter, HTTPException, Depends
from pydantic import BaseModel, EmailStr, constr
from sqlalchemy.orm import Session
import bcrypt
import hashlib
from app.db.database import get_db
from app.models.user import User
from fastapi.security import OAuth2PasswordBearer
from jose import JWTError, jwt
from app.core.config import settings
from app.core.security import ALGORITHM

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="api/v1/auth/login")

def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    credentials_exception = HTTPException(
        status_code=401,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, settings.SECRET_KEY, algorithms=[ALGORITHM])
        user_id: str = payload.get("sub")
        if user_id is None:
            raise credentials_exception
    except JWTError:
        raise credentials_exception
    user = db.query(User).filter(User.id == int(user_id)).first()
    if user is None:
        raise credentials_exception
    return user

router = APIRouter(prefix="/auth", tags=["auth"])

# -------------------------
# PASSWORD HANDLING
# -------------------------

def hash_password(password: str) -> str:
    # Pre-hash with SHA256 to handle long passwords and maintain consistency
    password_hash = hashlib.sha256(password.encode()).hexdigest().encode()
    salt = bcrypt.gensalt()
    return bcrypt.hashpw(password_hash, salt).decode()


def verify_password(password: str, hashed_password: str) -> bool:
    password_hash = hashlib.sha256(password.encode()).hexdigest().encode()
    return bcrypt.checkpw(password_hash, hashed_password.encode())


# -------------------------
# REQUEST SCHEMAS
# -------------------------
class SignupRequest(BaseModel):
    full_name: str
    email: EmailStr
    password: constr(min_length=8, max_length=128)


class LoginRequest(BaseModel):
    email: EmailStr
    password: str


# -------------------------
# SIGNUP (CREATE ACCOUNT)
# -------------------------
@router.post("/signup")
def signup(data: SignupRequest, db: Session = Depends(get_db)):
    # 1️⃣ Check if email already exists
    existing_user = db.query(User).filter(User.email == data.email).first()
    if existing_user:
        raise HTTPException(
            status_code=400,
            detail="Email already registered"
        )

    # 2️⃣ Create new user
    user = User(
        full_name=data.full_name,
        email=data.email,
        password_hash=hash_password(data.password),
    )

    # 3️⃣ Save to database
    db.add(user)
    db.commit()
    db.refresh(user)

    from app.core.security import create_access_token
    token = create_access_token(subject=str(user.id))
    return {
        "user_id": user.id,
        "email": user.email,
        "access_token": token,
        "token_type": "bearer"
    }


# -------------------------
# LOGIN
# -------------------------
@router.post("/login")
def login(data: LoginRequest, db: Session = Depends(get_db)):
    # 1️⃣ Find user by email
    user = db.query(User).filter(User.email == data.email).first()

    # 2️⃣ Validate credentials
    if not user or not verify_password(data.password, user.password_hash):
        raise HTTPException(
            status_code=401,
            detail="Invalid email or password"
        )

    from app.core.security import create_access_token
    token = create_access_token(subject=str(user.id))
    return {
        "user_id": user.id,
        "email": user.email,
        "access_token": token,
        "token_type": "bearer"
    }
