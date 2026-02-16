export type ExecutionMode = "normal" | "availability";

const EXECUTION_MODE_KEY = "dashboard_execution_mode_v1";

export const getExecutionMode = (): ExecutionMode => {
  if (typeof window === "undefined") return "normal";
  const raw = (window.localStorage.getItem(EXECUTION_MODE_KEY) || "").trim().toLowerCase();
  return raw === "availability" ? "availability" : "normal";
};

export const setExecutionMode = (mode: ExecutionMode) => {
  if (typeof window === "undefined") return;
  window.localStorage.setItem(EXECUTION_MODE_KEY, mode);
};

export const toggleExecutionMode = (mode: ExecutionMode): ExecutionMode => (
  mode === "normal" ? "availability" : "normal"
);

export const executionModeLabel = (mode: ExecutionMode): string => (
  mode === "availability" ? "가용성 모드" : "일반 모드"
);
