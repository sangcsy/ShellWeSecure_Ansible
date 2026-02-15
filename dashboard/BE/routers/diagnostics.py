from typing import List, Optional

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from core.auth import get_current_user
from models.schemas import AnsibleResultPayload, ActionRequest, AnsibleScriptPayload, AnsibleTaskResult, JobType, ActionStatusResponse
from services.ansible.runner import (
    run_scan,
    run_action,
    get_server_list
)
from services.data.history_repo import HistoryRepository
from services.data.action_repo import ActionRepository

router = APIRouter(
    prefix="/api/v1",
    tags=["diagnostics"],
    dependencies=[Depends(get_current_user)],
)

history_repo = HistoryRepository()
action_repo = ActionRepository()

class ScanRunRequest(BaseModel):
    server_name: Optional[str] = Field(default=None, alias="serverName")
    target_codes: Optional[List[str]] = Field(default=None, alias="targetCodes")

    class Config:
        populate_by_name = True

# --------------------------------------------------
# 1. 실행 (Trigger) API
# --------------------------------------------------
@router.post("/diagnostics/run")
def run_one_scan(
    req: Optional[ScanRunRequest] = None,
    server_name: Optional[str] = Query(default=None)
):
    """
    특정 서버에 대해 Ansible 진단 실행
    """
    resolved_server_name = (
        (req.server_name if req else None)
        or server_name
    )
    if not resolved_server_name:
        raise HTTPException(status_code=422, detail="serverName or server_name is required")

    servers = get_server_list()
    if resolved_server_name not in servers:
        raise HTTPException(
            status_code=404,
            detail=f"서버 '{resolved_server_name}'을(를) 찾을 수 없습니다.\n대상 서버: {servers}"
        )

    requested_codes = [c for c in (req.target_codes if req and req.target_codes else []) if c]
    history_id = run_scan(resolved_server_name, requested_codes or None)

    return {
        "status": "started",
        "historyId": history_id,
        "serverName": resolved_server_name
    }


@router.post("/diagnostics/run/all")
def run_all_diagnostics():
    """
    모든 서버에 대해 진단 실행
    """
    servers = get_server_list()

    tasks = []
    for server in servers:
        history_id = run_scan(server)
        tasks.append(history_id)

    return {
        "status": "started",
        "message": "모든 서버에 대한 진단을 시작했습니다.",
        "target_count": len(servers),
        "targets": servers,
        "history_ids": tasks
    }


@router.post("/action/run")
def run_one_action(server_name: str, req: ActionRequest):
    """
    특정 서버에 대해 Ansible 조치 실행
    """
    servers = get_server_list()
    if server_name not in servers:
        raise HTTPException(
            status_code=404,
            detail=f"서버 '{server_name}'을(를) 찾을 수 없습니다.\n대상 서버: {servers}"
        )

    history_id = run_action(server_name, req.target_codes)

    return {
        "status": "started",
        "historyId": history_id,
        "serverName": server_name
    }

# --------------------------------------------------
# 2. Ansible 결과 수신 API (Callback)
# --------------------------------------------------
@router.post("/scan/check_result/{history_id}")
def receive_scan_result(history_id: str, payload: AnsibleResultPayload):
    """
    [진단 결과 수신] Ansible check.yml 종료(SUCCESS, FAIL) 시 호출
    """
    full_result_data = payload.model_dump(by_alias=True)

    history_repo.update_status(
        history_id=history_id,
        job_type=JobType.SCAN,
        status=payload.status,
        result_data=full_result_data  # 전체 데이터를 통째로 넘김
    )

    return {"status": "ok", "received_id": history_id}

@router.post("/action/check_result/{history_id}")
def receive_action_result(history_id: str, payload: AnsibleResultPayload):
    """
    [진단 결과 수신] Ansible action.yml 종료(SUCCESS, FAIL) 시 호출
    """
    full_result_data = payload.model_dump(by_alias=True)

    history_repo.update_status(
        history_id=history_id,
        job_type=JobType.ACTION,
        status=payload.status,
        result_data=full_result_data
    )

    return {"status": "ok", "received_id": history_id}

@router.post("/action/check_result/{history_id}/{code}")
def receive_action_task_result(history_id: str, code: str, payload: AnsibleTaskResult):
    """
    [조치 Task 수신] Ansible이 Action 하나 끝낼 때마다 호출
    예: /action/check_result/H-1234/U-01
    """
    print(f"🔄 [Task] Action update: {history_id} -> {code} ({payload.status})")

    # 1. Payload를 딕셔너리로 변환 (대문자 키 유지)
    item_data = payload.model_dump(by_alias=True)

    # 2. 레포지토리의 '부분 업데이트' 함수 호출
    history_repo.update_single_item_status(
        history_id=history_id,
        job_type=JobType.ACTION,
        code=code,
        item_status=payload.status,
        item_result=item_data
    )

    return {"status": "ok", "updated_code": code}

#--------------------------------------------------
# 3. FE용 polling API
#--------------------------------------------------
@router.get("/scan/status/{history_id}")
async def get_scan_status(history_id: str):
    """
    특정 점검 이력의 상태 조회 (FE용 Polling API)
    """
    record = history_repo.get_status_only(history_id)
    if not record:
        raise HTTPException(
            status_code=404,
            detail=f"History ID '{history_id}' not found."
        )

    return {
        "historyId": history_id,
        "status": record["status"]
    }

@router.get("/action/status/{history_id}", response_model=ActionStatusResponse)
async def get_action_status(history_id: str):
    """
    [Polling] 특정 조치 이력(history_id)의 실시간 진행 상태 조회
    """
    status_data = action_repo.get_status(history_id)

    if not status_data:
        raise HTTPException(status_code=404, detail="Action history not found")

    return status_data
