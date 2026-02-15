// app/App.tsx
import { Routes, Route, Navigate } from "react-router-dom";
import ScanHomeContainer from "./components/ScanHomeContainer";
import { SecurityDashboard } from "./components/SecurityDashboard";
import { Toaster } from "./components/ui/sonner";

export default function App() {
  return (
    <>
      <Routes>
        <Route path="/" element={<ScanHomeContainer />} />
        <Route path="/dashboard/report/:historyId" element={<SecurityDashboard />} />

        {/* 없는 경로는 홈으로 */}
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      <Toaster />
    </>
  );
}
