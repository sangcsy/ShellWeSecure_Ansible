import { createRoot } from "react-dom/client";
import { BrowserRouter } from "react-router-dom";
import App from "./app/App.tsx";
import { ThemeModeProvider } from "./app/components/ui/theme-mode";
import "./styles/index.css";

createRoot(document.getElementById("root")!).render(
  <ThemeModeProvider>
    <BrowserRouter>
      <App />
    </BrowserRouter>
  </ThemeModeProvider>
);
