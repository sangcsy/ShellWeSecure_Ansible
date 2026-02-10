from starlette.middleware.base import BaseHTTPMiddleware
from fastapi import Request
from fastapi.responses import JSONResponse
from core.config import settings

class IPAccessControlMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        client_ip = request.client.host
        
        # 설정된 IP 리스트에 없으면 403 Forbidden 반환
        if client_ip not in settings.ALLOWED_IPS:
            return JSONResponse(
                status_code=403,
                content={"detail": f"Access Denied: Your IP ({client_ip}) is not allowed."}
            )
        
        response = await call_next(request)
        return response