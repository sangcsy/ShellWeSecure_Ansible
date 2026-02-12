from fastapi import APIRouter, BackgroundTasks, HTTPException
from pydantic import BaseModel
from typing import List

from services.ansible_runner import run_ansible_playbook, get_ansible_server_list, run_all_diagnostics_task
from services.history_service import get_server_latest_history

from models.schemas import HistoryItem

router = APIRouter(
    prefix="/api/v1",
    tags=["diagnostics"]
)

# 요청 스키마 (Ansible 실행에는 serverName이 핵심)
class AnsibleRequest(BaseModel):
    serverName: str 

@router.post("/diagnostics/run")
def trigger_diagnosis(request: AnsibleRequest, background_tasks: BackgroundTasks):
    """
    [진단 실행] Ansible Playbook을 실행합니다.
    """
    if not request.serverName:
        raise HTTPException(status_code=400, detail="serverName은 필수입니다.")

    # 백그라운드에서 Ansible 실행
    background_tasks.add_task(run_ansible_playbook, request.serverName)
    
    return {
        "status": "started",
        "message": f"Ansible 진단 요청됨: {request.serverName}",
        "command": f"ansible-playbook playbooks/check.yml --limit {request.serverName}"
    }

@router.post("/diagnostics/run/all")
async def run_all_diagnostics(background_tasks: BackgroundTasks):
    # 1. 사용자에게 보여줄 리스트 확보
    servers = get_ansible_server_list()
    
    if not servers:
        return {"status": "error", "message": "대상 서버가 없습니다."}

    # 2. 실제 실행은 ansible-playbook의 대상을 'all'로 지정
    # 개별 실행 함수가 run_ansible(host) 형태라면, host 인자에 "all"을 넘김
    background_tasks.add_task(run_all_diagnostics_task)
    
    return {
        "status": "success",
        "message": "모든 서버에 대한 진단을 시작했습니다.",
        "target_count": len(servers),
        "targets": servers
    }

@router.get("/diagnostics/status", response_model=List[HistoryItem])
async def get_dashboard_status():
    """
    [대시보드 메인] 서버별 최신 진단 이력(HistoryItem) 리스트 반환
    """
    return get_server_latest_history()