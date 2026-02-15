from fastapi import FastAPI
from core.config import settings
from core.middleware import IPAccessControlMiddleware
from routers import dashboard, home, diagnostics

app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION
)

# 1. IP 접근 제어 미들웨어 등록
app.add_middleware(IPAccessControlMiddleware)

# 2. 라우터 등록
app.include_router(dashboard.router)
app.include_router(home.router)
app.include_router(diagnostics.router)

@app.get("/")
def health_check():
    return {"status": "ok", "message": "Dashboard API is running securely."}