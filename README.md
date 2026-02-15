# AutoEver_Automated_Diagnostics

# 구조
```
AutoEver_Automated_Diagnostics/
├── .github/
│   └── workflows/
│       └── security-check.yml   # 아까 만든 CI/CD (ShellCheck + Ansible-lint)
├── ansible/                     # [PM/Ansible 담당] 배포 및 실행 제어
│   ├── inventory/
│   │   └── hosts.ini            # 서버 목록 (Linux, Windows 그룹 정의)
│   ├── playbooks/
│   │   ├── site.yml             # 전체 실행용 메인 플레이북
│   │   ├── unix_audit.yml       # 리눅스 점검 로직
│   │   └── win_audit.yml        # 윈도우 점검 로직
│   └── ansible.cfg              # Ansible 설정 (Forks, Timeout 등)
├── scripts/                     # [Dev 1, 2, 3 담당] 핵심 점검 로직
│   ├── unix/                    # 리눅스용 (Bash)
│   │   ├── common.sh            # 공통 함수 (JSON 포맷팅 함수 등)
│   │   ├── U-01.sh              # 계정 관리 (Dev 1)
│   │   ├── U-20.sh              # 파일 관리 (Dev 2)
│   │   └── ...
│   ├── windows/                 # 윈도우용 (PowerShell)
│   │   ├── common.ps1           # 공통 함수
│   │   ├── W-01.ps1             # 계정 관리 (Dev 1)
│   │   └── ...
│   ├── dbms/                    # (Dev 4 지원) DBMS 점검 스크립트
│   └── web/                     # (Dev 4 지원) Web 점검 스크립트
├── tools/                       # [리포팅 담당] 결과 취합 및 엑셀 변환
│   ├── converter.py             # JSON -> Excel 변환 파이썬 코드
│   └── templates/
│       └── report_template.xlsx # 엑셀 양식 파일
├── docs/                        # [공통] 문서 및 기준 정보
│   ├── standards/
│   │   └── output_schema.json   # ★중요★ JSON 출력 표준 정의서
│   └── requirements/
│       ├── unix_list.csv        # 업로드한 KISA 항목 리스트
│       └── win_list.csv
├── .gitignore                   # 불필요한 파일 제외
├── README.md                    # 프로젝트 설명 및 실행 가이드
└── requirements.txt             # Python 의존성 (pandas, openpyxl 등)
```

# 브랜치/커밋 규칙
```
브랜치 네이밍 (Branch Naming)
구조:
	develop/[대상]/[분류]			: develop/rocky/계정관리
	feature/[이니셜]-[작업요약]	: feature/JYS-rocky9-U01-U20
	
커밋 메시지 (Commit Message)
구조:
	[코드] 작업 내용				: [U-01] root 원격 접속 제한 로직 추가
								: [Common] JSON 출력 포맷 버그 수정
```

# 인증 설정(MVP, DB 없음)
백엔드 로그인 기능은 `tools/.env`의 인증 환경변수를 사용합니다.

1. 템플릿 복사 후 값 입력
```bash
cp tools/.env.shared.example tools/.env
```

2. 아래 값 설정
- `AUTH_SECRET_KEY`
- `AUTH_ADMIN_USERNAME`
- `AUTH_ADMIN_PASSWORD_HASH` (bcrypt 해시)

3. bcrypt 해시 생성 예시
```bash
python3 -c "import bcrypt,getpass; p=getpass.getpass('Password: '); print(bcrypt.hashpw(p.encode(), bcrypt.gensalt()).decode())"
```

4. 백엔드 실행
```bash
cd dashboard/BE
uvicorn main:app --reload
```
