import React from 'react';
import { LayoutDashboard, Sliders, Network, BrainCircuit, LineChart, BellRing } from 'lucide-react';

export type ViewTab = 'OVERVIEW' | 'VALVES' | 'SCHEMATIC' | 'EDGE_AI' | 'ANALYTICS' | 'LOGS';

interface SidebarProps {
  activeTab: ViewTab;
  onSelectTab: (tab: ViewTab) => void;
  unacknowledgedAlarmsCount: number;
  attentionPredictionsCount: number;
}

export const Sidebar: React.FC<SidebarProps> = ({
  activeTab,
  onSelectTab,
  unacknowledgedAlarmsCount,
  attentionPredictionsCount,
}) => {
  const navItems = [
    {
      id: 'OVERVIEW' as ViewTab,
      label: 'Flow Telemetry',
      icon: LayoutDashboard,
      badge: null,
    },
    {
      id: 'VALVES' as ViewTab,
      label: 'Valve Control',
      icon: Sliders,
      badge: null,
    },
    {
      id: 'SCHEMATIC' as ViewTab,
      label: 'SCADA Schematic',
      icon: Network,
      badge: null,
    },
    {
      id: 'EDGE_AI' as ViewTab,
      label: 'Edge-AI Predictor',
      icon: BrainCircuit,
      badge: attentionPredictionsCount > 0 ? attentionPredictionsCount : null,
      badgeColor: 'bg-[#c0c1ff]/20 text-[#c0c1ff] border-[#c0c1ff]/40',
    },
    {
      id: 'ANALYTICS' as ViewTab,
      label: 'Analytics & Trends',
      icon: LineChart,
      badge: null,
    },
    {
      id: 'LOGS' as ViewTab,
      label: 'Alarms & Logs',
      icon: BellRing,
      badge: unacknowledgedAlarmsCount > 0 ? unacknowledgedAlarmsCount : null,
      badgeColor: 'bg-[#EF4444]/20 text-[#ffb4ab] border-[#EF4444]/50 animate-pulse',
    },
  ];

  return (
    <aside className="w-full md:w-64 bg-[#11131d] border-b md:border-b-0 md:border-r border-[#272935] flex-shrink-0 p-3 flex md:flex-col justify-between overflow-x-auto md:overflow-visible">
      <div className="flex md:flex-col gap-1 w-full">
        <div className="hidden md:block px-3 py-2 mb-2 text-[10px] font-mono uppercase tracking-wider text-[#bec8d2]/50 font-bold">
          Navigation Modules
        </div>
        {navItems.map((item) => {
          const Icon = item.icon;
          const isActive = activeTab === item.id;
          return (
            <button
              key={item.id}
              onClick={() => onSelectTab(item.id)}
              className={`flex items-center justify-between px-3.5 py-2.5 rounded-lg text-xs font-medium transition-all duration-200 whitespace-nowrap ${
                isActive
                  ? 'glass-panel-active text-[#89ceff] font-semibold'
                  : 'text-[#bec8d2]/80 hover:text-[#e1e1f1] hover:bg-[#1d1f2a]/80'
              }`}
            >
              <div className="flex items-center gap-3">
                <Icon className={`w-4 h-4 ${isActive ? 'text-[#89ceff]' : 'text-[#bec8d2]/60'}`} />
                <span>{item.label}</span>
              </div>
              {item.badge !== null && (
                <span
                  className={`px-1.5 py-0.5 text-[10px] font-mono rounded-full border ${item.badgeColor}`}
                >
                  {item.badge}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* System Status Panel Footer */}
      <div className="hidden md:block mt-auto p-3 rounded-lg bg-[#191b26] border border-[#272935] text-xs font-mono space-y-2">
        <div className="flex items-center justify-between text-[#bec8d2]/70 text-[11px]">
          <span>GATEWAY CHASSIS:</span>
          <span className="text-[#89ceff]">CYBER-GW-09</span>
        </div>
        <div className="flex items-center justify-between text-[#bec8d2]/70 text-[11px]">
          <span>MODBUS/TCP:</span>
          <span className="text-[#4edea3]">100% ONLINE</span>
        </div>
        <div className="w-full bg-[#272935] h-1.5 rounded-full overflow-hidden">
          <div className="bg-gradient-to-r from-[#0ea5e9] to-[#4edea3] h-full w-[92%]" />
        </div>
        <div className="text-[10px] text-[#bec8d2]/50 text-center">
          LATENCY: 1.2ms | PACKET LOSS: 0%
        </div>
      </div>
    </aside>
  );
};
