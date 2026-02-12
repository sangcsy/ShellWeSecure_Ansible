// components/modals/RemediationModal.tsx
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "./ui/dialog";
import { Button } from "./ui/button";
import { Eye, Loader2 } from "lucide-react";


export type RemediationState = "idle" | "running" | "success" | "failed";

type Severity = "critical" | "high" | "medium" | "low";
type Status = "양호" | "취약" | "수동 확인 필요" | "점검 불가";

type Vulnerability = {
  id: string;
  code: string;
  title: string;
  severity: Severity;
  category: string;
  status: Status;
  discoveredDate: string;
  description: string;
  currentState: string;
  recommendedState: string;
  operationalMeaning: string;
  inspectionCode: string;
};



type Props = {
  open: boolean;
  onOpenChange: (v: boolean) => void;
  isDarkMode: boolean;

  items: Vulnerability[]; // 모달에 보여줄 취약 목록
  stateByCode: Record<string, RemediationState>;
  errorByCode: Record<string, string | undefined>;
  bulkRunning: boolean;

  onRemediateAll: () => void;
  onRemediateOne: (code: string) => void;
  onOpenDetail: (code: string) => void;
};

const badge = (s: RemediationState) => {
  switch (s) {
    case "idle": return "text-gray-400";
    case "running": return "text-yellow-400";
    case "success": return "text-green-500";
    case "failed": return "text-red-500";
  }
};

const label = (s: RemediationState) => {
  switch (s) {
    case "idle": return "대기";
    case "running": return "진행중";
    case "success": return "성공";
    case "failed": return "실패";
  }
};

export function RemediationModal({
  open, onOpenChange, isDarkMode,
  items, stateByCode, errorByCode, bulkRunning,
  onRemediateAll, onRemediateOne, onOpenDetail,
}: Props) {
  const cardBg = isDarkMode ? "bg-zinc-950" : "bg-white";
  const borderColor = isDarkMode ? "border-zinc-800" : "border-gray-200";
  const textSecondary = isDarkMode ? "text-gray-500" : "text-gray-600";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/50" : "hover:bg-gray-100";

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className={`max-w-5xl ${cardBg} border ${borderColor} font-mono`}>
        <DialogHeader>
          <div className="flex items-center justify-between gap-3">
            <DialogTitle className="text-base">조치하기</DialogTitle>
            <Button
              onClick={onRemediateAll}
              disabled={bulkRunning || items.length === 0}
              className="h-8 text-xs"
            >
              {bulkRunning ? <Loader2 className="size-4 animate-spin mr-2" /> : null}
              모두 조치하기
            </Button>
          </div>
          <div className={`text-xs ${textSecondary}`}>
            취약 항목 {items.length}개 (개별 조치 또는 전체 조치 실행)
          </div>
        </DialogHeader>

        <div className="max-h-[60vh] overflow-auto">
          <table className="w-full text-xs">
            <thead className={`sticky top-0 ${cardBg}`}>
              <tr className={`border-b ${borderColor} ${textSecondary}`}>
                <th className="text-left py-2 px-3 font-normal">코드</th>
                <th className="text-left py-2 px-3 font-normal">검사항목</th>
                <th className="text-left py-2 px-3 font-normal">카테고리</th>
                <th className="text-left py-2 px-3 font-normal">상태</th>
                <th className="text-left py-2 px-3 font-normal">심각도</th>
                <th className="text-left py-2 px-3 font-normal">실행상태</th>
                <th className="text-left py-2 px-3 font-normal"></th>
              </tr>
            </thead>
            <tbody>
              {items.map((v) => {
                const st = stateByCode[v.code] ?? "idle";
                const err = errorByCode[v.code];
                const running = st === "running" || bulkRunning;

                return (
                  <tr key={v.id} className={`border-b ${borderColor} ${hoverBg}`}>
                    <td className="py-2 px-3 text-orange-500">{v.code}</td>
                    <td className="py-2 px-3">
                      <div>{v.title}</div>
                      <div className={`text-[10px] ${textSecondary}`}>{v.description}</div>
                      {err ? <div className="text-[10px] text-red-500 mt-1">에러: {err}</div> : null}
                    </td>
                    <td className={`py-2 px-3 ${textSecondary}`}>{v.category}</td>
                    <td className="py-2 px-3">{v.status}</td>
                    <td className="py-2 px-3">{v.severity}</td>
                    <td className="py-2 px-3">
                      <span className={badge(st)}>
                        {st === "running" ? "●" : "●"} {label(st)}
                      </span>
                    </td>
                    <td className="py-2 px-3 flex gap-2">
                      <Button
                        variant="outline"
                        className="h-7 px-2 text-[10px]"
                        onClick={() => onOpenDetail(v.code)}
                        disabled={bulkRunning}
                      >
                        <Eye className="size-3 mr-1" />
                        상세
                      </Button>
                      <Button
                        className="h-7 px-2 text-[10px]"
                        onClick={() => onRemediateOne(v.code)}
                        disabled={running}
                      >
                        {st === "running" ? <Loader2 className="size-3 animate-spin mr-1" /> : null}
                        조치하기
                      </Button>
                    </td>
                  </tr>
                );
              })}
              {items.length === 0 && (
                <tr>
                  <td colSpan={7} className={`py-6 text-center text-xs ${textSecondary}`}>
                    조치할 취약 항목이 없습니다.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>
      </DialogContent>
    </Dialog>
  );
}
