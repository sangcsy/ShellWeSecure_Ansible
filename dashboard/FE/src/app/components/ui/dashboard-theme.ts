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
      bgColor: "bg-[#0b0f10]",
      cardBg: "bg-[#11161a]",
      borderColor: "border-[#2a3339]",
      textPrimary: "text-[#f1f5f9]",
      textSecondary: "text-[#9fb0b8]",
      hoverBg: "hover:bg-[#182127]",
      panelShadow: "shadow-lg shadow-black/40",
      tableHeadBg: "bg-[#161d22]",
      dividerTone: "text-[#5d707a]",
    };
  }

  return {
    bgColor: "bg-[#f3f6f8]",
    cardBg: "bg-[#ffffff]",
    borderColor: "border-[#cfd8de]",
    textPrimary: "text-[#1f2a33]",
    textSecondary: "text-[#586974]",
    hoverBg: "hover:bg-[#eef3f6]",
    panelShadow: "shadow-md shadow-slate-300/55",
    tableHeadBg: "bg-[#edf2f5]",
    dividerTone: "text-[#9aabb5]",
  };
}
