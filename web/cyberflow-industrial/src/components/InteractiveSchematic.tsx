import React, { useState } from 'react';
import { Network, Activity, Zap, Info, Eye, Sliders } from 'lucide-react';
import { ValveNode, TelemetryPoint } from '../types';

interface InteractiveSchematicProps {
  valves: ValveNode[];
  telemetry: TelemetryPoint;
  onSelectValve: (valveId: string) => void;
  onToggleValveStatus: (valveId: string) => void;
}

export const InteractiveSchematic: React.FC<InteractiveSchematicProps> = ({
  valves,
  telemetry,
  onSelectValve,
  onToggleValveStatus,
}) => {
  const [selectedValveId, setSelectedValveId] = useState<string | null>('V-101');
  const [showPressureHeatmap, setShowPressureHeatmap] = useState(false);

  const selectedValve = valves.find((v) => v.id === selectedValveId);

  return (
    <div className="space-y-6">
      {/* Header & Controls Bar */}
      <div className="glass-panel p-5 rounded-2xl border border-[#272935] flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <Network className="w-5 h-5 text-[#89ceff]" />
            <h2 className="text-xl font-bold text-[#e1e1f1] font-sans">
              2D Hydraulic Process Diagram (P&ID)
            </h2>
          </div>
          <p className="text-xs text-[#bec8d2]/70 font-sans mt-0.5">
            Real-time visual SCADA schematic showing fluid flow dynamics, active valves, and pressure nodes.
          </p>
        </div>

        <div className="flex items-center gap-3">
          <button
            onClick={() => setShowPressureHeatmap(!showPressureHeatmap)}
            className={`px-3 py-1.5 rounded-lg border text-xs font-mono font-medium transition-all flex items-center gap-2 ${
              showPressureHeatmap
                ? 'bg-[#c0c1ff]/20 border-[#c0c1ff]/50 text-[#c0c1ff]'
                : 'bg-[#272935] border-[#3e4850] text-[#bec8d2] hover:text-[#e1e1f1]'
            }`}
          >
            <Eye className="w-3.5 h-3.5" />
            <span>PRESSURE HEATMAP</span>
          </button>
        </div>
      </div>

      {/* Main Interactive Vector SCADA Canvas */}
      <div className="grid grid-cols-1 lg:grid-cols-4 gap-6">
        <div className="lg:col-span-3 glass-panel rounded-2xl p-6 border border-[#272935] relative overflow-hidden bg-[#0b0e18]">
          <div className="absolute top-4 left-4 z-10 flex items-center gap-2 bg-[#191b26]/90 px-3 py-1.5 rounded-lg border border-[#272935] text-xs font-mono">
            <span className="w-2 h-2 rounded-full bg-[#4edea3] animate-ping" />
            <span>LAMINAR FLOW ACTIVE</span>
          </div>

          {/* SVG P&ID Vector Diagram */}
          <div className="w-full h-[440px] flex items-center justify-center">
            <svg
              viewBox="0 0 1000 500"
              className="w-full h-full select-none"
              style={{ filter: showPressureHeatmap ? 'drop-shadow(0 0 10px rgba(192, 193, 255, 0.2))' : 'none' }}
            >
              {/* Background Grid Lines */}
              <pattern id="grid" width="40" height="40" patternUnits="userSpaceOnUse">
                <path d="M 40 0 L 0 0 0 40" fill="none" stroke="#1d1f2a" strokeWidth="1" />
              </pattern>
              <rect width="1000" height="500" fill="url(#grid)" />

              {/* Piping Network Paths */}
              {/* Main Intake Pipe */}
              <path
                d="M 50 250 L 220 250"
                stroke={showPressureHeatmap ? '#EF4444' : '#0ea5e9'}
                strokeWidth="12"
                fill="none"
                strokeLinecap="round"
              />
              <path
                d="M 50 250 L 220 250"
                stroke="#89ceff"
                strokeWidth="4"
                fill="none"
                className="animate-flow"
              />

              {/* Primary Clarifier Tank */}
              <rect
                x="220"
                y="170"
                width="140"
                height="160"
                rx="12"
                fill="#191b26"
                stroke="#0ea5e9"
                strokeWidth="2"
              />
              <text x="290" y="240" fill="#e1e1f1" fontSize="12" fontFamily="Outfit" textAnchor="middle" fontWeight="bold">
                CLARIFIER TANK
              </text>
              <text x="290" y="260" fill="#89ceff" fontSize="11" fontFamily="JetBrains Mono" textAnchor="middle">
                {telemetry.turbidity} NTU
              </text>

              {/* Pipe from Clarifier to Filtration Bank */}
              <path
                d="M 360 250 L 520 250"
                stroke="#0ea5e9"
                strokeWidth="10"
                fill="none"
              />
              <path
                d="M 360 250 L 520 250"
                stroke="#89ceff"
                strokeWidth="3"
                fill="none"
                className="animate-flow"
              />

              {/* Filtration Bank A */}
              <rect
                x="520"
                y="150"
                width="130"
                height="200"
                rx="12"
                fill="#191b26"
                stroke="#4edea3"
                strokeWidth="2"
              />
              <text x="585" y="240" fill="#e1e1f1" fontSize="12" fontFamily="Outfit" textAnchor="middle" fontWeight="bold">
                FILTRATION BANK
              </text>
              <text x="585" y="260" fill="#4edea3" fontSize="11" fontFamily="JetBrains Mono" textAnchor="middle">
                PURITY 99.4%
              </text>

              {/* High Pressure Booster Pump P-301 */}
              <path
                d="M 650 250 L 780 250"
                stroke={showPressureHeatmap ? '#EF4444' : '#c0c1ff'}
                strokeWidth="10"
                fill="none"
              />
              <path
                d="M 650 250 L 780 250"
                stroke="#c0c1ff"
                strokeWidth="3"
                fill="none"
                className="animate-flow"
              />

              <circle cx="780" cy="250" r="32" fill="#1d1f2a" stroke="#c0c1ff" strokeWidth="3" />
              <circle cx="780" cy="250" r="12" fill="#3131c0" className="animate-spin" />
              <text x="780" y="295" fill="#c0c1ff" fontSize="11" fontFamily="JetBrains Mono" textAnchor="middle">
                BOOSTER P-301
              </text>

              {/* Pipe to Distribution Outflow */}
              <path
                d="M 812 250 L 950 250"
                stroke="#0ea5e9"
                strokeWidth="12"
                fill="none"
                strokeLinecap="round"
              />
              <path
                d="M 812 250 L 950 250"
                stroke="#89ceff"
                strokeWidth="4"
                fill="none"
                className="animate-flow"
              />

              {/* Branch Pipe to Chemical Dosing V-302 */}
              <path
                d="M 585 150 L 585 80 L 720 80"
                stroke="#c0c1ff"
                strokeWidth="6"
                fill="none"
              />

              {/* Interactive Valve Nodes on Schematic */}
              {valves.map((v) => {
                let cx = 135;
                let cy = 250;
                if (v.id === 'V-101') { cx = 135; cy = 250; }
                if (v.id === 'V-102') { cx = 440; cy = 250; }
                if (v.id === 'V-201') { cx = 480; cy = 200; }
                if (v.id === 'V-202') { cx = 585; cy = 370; }
                if (v.id === 'V-301') { cx = 710; cy = 250; }
                if (v.id === 'V-302') { cx = 650; cy = 80; }

                const isSelected = selectedValveId === v.id;
                const isOpen = v.openPercentage > 0;

                return (
                  <g
                    key={v.id}
                    className="cursor-pointer transition-transform hover:scale-110"
                    onClick={() => {
                      setSelectedValveId(v.id);
                      onSelectValve(v.id);
                    }}
                  >
                    {/* Valve Body Outer Glow */}
                    <circle
                      cx={cx}
                      cy={cy}
                      r="18"
                      fill={isOpen ? '#0ea5e9' : '#272935'}
                      fillOpacity={isOpen ? '0.3' : '0.8'}
                      stroke={isSelected ? '#89ceff' : isOpen ? '#0ea5e9' : '#3e4850'}
                      strokeWidth={isSelected ? '3' : '2'}
                    />
                    <polygon
                      points={`${cx - 8},${cy - 8} ${cx + 8},${cy + 8} ${cx - 8},${cy + 8} ${cx + 8},${cy - 8}`}
                      fill={isOpen ? '#89ceff' : '#88929b'}
                    />
                    <text
                      x={cx}
                      y={cy - 24}
                      fill={isSelected ? '#89ceff' : '#e1e1f1'}
                      fontSize="10"
                      fontFamily="JetBrains Mono"
                      fontWeight="bold"
                      textAnchor="middle"
                    >
                      {v.id} ({v.openPercentage}%)
                    </text>
                  </g>
                );
              })}
            </svg>
          </div>
        </div>

        {/* Selected Valve SCADA Inspector Card */}
        <div className="glass-panel rounded-2xl p-5 border border-[#272935] space-y-4">
          <div className="flex items-center justify-between border-b border-[#272935] pb-3">
            <span className="text-xs font-mono text-[#bec8d2]/70 uppercase">Valve Inspector</span>
            <span className="px-2 py-0.5 text-[10px] font-mono bg-[#0ea5e9]/20 text-[#89ceff] rounded">
              LIVE NODE
            </span>
          </div>

          {selectedValve ? (
            <div className="space-y-4">
              <div>
                <span className="text-xs font-mono text-[#89ceff] font-bold">{selectedValve.id}</span>
                <h3 className="text-base font-bold text-[#e1e1f1] font-sans">{selectedValve.name}</h3>
                <span className="text-xs text-[#bec8d2]/60 font-mono">{selectedValve.zone}</span>
              </div>

              <div className="bg-[#191b26] p-3 rounded-xl border border-[#272935] space-y-2 text-xs font-mono">
                <div className="flex justify-between">
                  <span className="text-[#bec8d2]/60">State:</span>
                  <span className="text-[#4edea3] font-bold">{selectedValve.status}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-[#bec8d2]/60">Position:</span>
                  <span className="text-[#89ceff] font-bold">{selectedValve.openPercentage}% Open</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-[#bec8d2]/60">In-line Flow:</span>
                  <span className="text-[#e1e1f1]">{selectedValve.flowRate} L/min</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-[#bec8d2]/60">Actuator:</span>
                  <span className="text-[#c0c1ff]">{selectedValve.actuatorType}</span>
                </div>
              </div>

              <button
                onClick={() => onToggleValveStatus(selectedValve.id)}
                className="w-full py-2 rounded-lg bg-[#0ea5e9]/20 border border-[#0ea5e9]/40 text-[#89ceff] font-mono text-xs font-bold hover:bg-[#0ea5e9]/30 transition-all flex items-center justify-center gap-2"
              >
                <Sliders className="w-4 h-4" />
                <span>TOGGLE VALVE STATE</span>
              </button>
            </div>
          ) : (
            <div className="text-center py-8 text-xs font-mono text-[#bec8d2]/50">
              Select any valve on the SCADA diagram to inspect telemetry.
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
