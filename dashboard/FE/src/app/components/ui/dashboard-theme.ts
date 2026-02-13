export type DashboardThemeTokens = {
  bgColor: string;
  cardBg: string;
  borderColor: string;
  textPrimary: string;
  textSecondary: string;
  hoverBg: string;
  panelShadow: string;
  tableHeadBg: string;
  dividerTone: string;
};

export function getDashboardTheme(isDarkMode: boolean): DashboardThemeTokens {
  if (isDarkMode) {
    return {
      bgColor: "bg-black",
      cardBg: "bg-zinc-950/95",
      borderColor: "border-zinc-700",
      textPrimary: "text-gray-300",
      textSecondary: "text-gray-500",
      hoverBg: "hover:bg-zinc-900/70",
      panelShadow: "shadow-lg shadow-black/35",
      tableHeadBg: "bg-zinc-900",
      dividerTone: "text-gray-700",
    };
  }

  return {
    bgColor: "bg-slate-100",
    cardBg: "bg-white",
    borderColor: "border-slate-300",
    textPrimary: "text-gray-900",
    textSecondary: "text-gray-600",
    hoverBg: "hover:bg-slate-50",
    panelShadow: "shadow-md shadow-slate-300/60",
    tableHeadBg: "bg-slate-100",
    dividerTone: "text-gray-400",
  };
}
