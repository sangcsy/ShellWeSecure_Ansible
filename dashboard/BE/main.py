from fastapi import FastAPI
from core.config import settings
from core.middleware import IPAccessControlMiddleware
from routers import auth, dashboard, home, diagnostics

app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION
)

# 1. IP 접근 제어 미들웨어 등록
app.add_middleware(IPAccessControlMiddleware)

# 2. 라우터 등록
app.include_router(auth.router)
app.include_router(dashboard.router)
app.include_router(home.router)
app.include_router(diagnostics.router)


@app.on_event("startup")
def validate_auth_settings():
    missing = []
    if not settings.AUTH_SECRET_KEY.strip():
        missing.append("AUTH_SECRET_KEY")
    if not settings.AUTH_ADMIN_USERNAME.strip():
        missing.append("AUTH_ADMIN_USERNAME")
    if not settings.AUTH_ADMIN_PASSWORD_HASH.strip():
        missing.append("AUTH_ADMIN_PASSWORD_HASH")
    if missing:
        raise RuntimeError(
            "Missing required auth environment variables: " + ", ".join(missing)
        )

@app.get("/")
def health_check():
    return {"status": "ok", "message": "Dashboard API is running securely."}
