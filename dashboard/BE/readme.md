```
dashboard/
└── BE/
    ├── main.py               # 실행 파일 (진입점)
    ├── requirements.txt      # 패키지 목록
    ├── core/                 # 설정, 미들웨어
    │   ├── config.py
    │   └── middleware.py
    ├── models/               # Pydantic 스키마
    │   └── schemas.py
    └── routers/              # API 라우터
        └── dashboard.py
```