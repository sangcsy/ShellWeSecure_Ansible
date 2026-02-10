from typing import List

class Settings:
    PROJECT_NAME: str = "Security Vulnerability Dashboard"
    VERSION: str = "1.0.0"
    
    # 접근을 허용할 IP 리스트 (로컬 테스트용 IP 포함)
    ALLOWED_IPS: List[str] = ["127.0.0.1", "::1", "localhost"]

settings = Settings()