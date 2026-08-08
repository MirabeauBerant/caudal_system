import React from 'react';
import { Activity, ShieldAlert, Cpu, RefreshCw, Zap, Database, Clock } from 'lucide-react';
import { PlantOverviewMetrics } from '../types';

interface HeaderProps {
  metrics: PlantOverviewMetrics;
  isStreaming: boolean;
  onToggleStreaming: () => void;
  onEmergencyStop: () => void;
  currentTime: string;
}

export const Header: React.FC<HeaderProps> = ({
  metrics,
  isStreaming,
  onToggleStreaming,
  onEmergencyStop,
  currentTime,
}) => {
  return (
    <header className="border-b border-zinc-800 bg-[#090a0f]/95 backdrop-blur-md sticky top-0 z-40 px-4 lg:px-6 py-3">
      <div className="flex flex-col sm:flex-row items-center justify-between gap-3">
        {/* Brand & System Identifier */}
        <div className="flex items-center gap-3">
          <div className="relative flex items-center justify-center w-10 h-10 rounded-lg bg-gradient-to-br from-cyan-500 to-blue-600 p-0.5 shadow-lg shadow-cyan-500/20">
            <div className="w-full h-full bg-[#090a0f] rounded-[7px] flex items-center justify-center">
              <Activity className="w-5 h-5 text-cyan-400 animate-pulse" />
            </div>
          </div>
          <div>
            <div className="flex items-center gap-2">
              <h1 className="text-xl font-black tracking-widest uppercase text-zinc-100 font-display">
                CYBERFLOW
              </h1>
              <span className="px-2 py-0.5 text-[10px] font-mono font-bold uppercase tracking-widest bg-cyan-500/20 text-cyan-300 border border-cyan-500/40 rounded">
                EDGE SCADA v4.2
              </span>
            </div>
            <p className="text-[11px] text-zinc-400 font-mono tracking-wider flex items-center gap-2 font-semibold">
              <span>FACILITY ID: US-WEST-PLANT-09</span>
              <span className="text-zinc-600">•</span>
              <span className="text-emerald-400 flex items-center gap-1">
                <span className="w-2 h-2 rounded-full bg-emerald-400 animate-ping" />
                EDGE SYNCED
              </span>
            </p>
          </div>
        </div>

        {/* Live System Metrics Badges */}
        <div className="hidden lg:flex items-center gap-5 bg-zinc-900/90 px-4 py-2 rounded-lg border border-zinc-800 text-xs font-mono">
          <div className="flex items-center gap-2">
            <Cpu className="w-4 h-4 text-cyan-400" />
            <div>
              <span className="text-zinc-400 font-bold uppercase text-[10px] tracking-wider block">Edge AI Engine</span>
              <span className="text-cyan-300 font-black tracking-tight">{metrics.edgeAiConfidencePercent}% CONFIDENCE</span>
            </div>
          </div>
          <div className="h-6 w-[1px] bg-zinc-800" />
          <div className="flex items-center gap-2">
            <Database className="w-4 h-4 text-emerald-400" />
            <div>
              <span className="text-zinc-400 font-bold uppercase text-[10px] tracking-wider block">Firebase Sync</span>
              <span className="text-emerald-400 font-black tracking-tight">ONLINE (0.4ms)</span>
            </div>
          </div>
          <div className="h-6 w-[1px] bg-zinc-800" />
          <div className="flex items-center gap-2">
            <Zap className="w-4 h-4 text-indigo-400" />
            <div>
              <span className="text-zinc-400 font-bold uppercase text-[10px] tracking-wider block">System Flow</span>
              <span className="text-indigo-300 font-black tracking-tight">{metrics.totalFlowRate.toLocaleString()} L/MIN</span>
            </div>
          </div>
        </div>

        {/* Action Controls & Clock */}
        <div className="flex items-center gap-3 w-full sm:w-auto justify-end">
          <div className="hidden md:flex items-center gap-2 text-xs font-mono font-bold text-zinc-300 bg-zinc-900 px-3 py-1.5 rounded-md border border-zinc-800">
            <Clock className="w-3.5 h-3.5 text-cyan-400" />
            <span>{currentTime}</span>
          </div>

          <button
            onClick={onToggleStreaming}
            className={`flex items-center gap-2 px-3 py-1.5 text-xs font-mono font-extrabold uppercase tracking-wider rounded-md border transition-all ${
              isStreaming
                ? 'bg-cyan-500/20 border-cyan-500/50 text-cyan-300 shadow-sm shadow-cyan-500/20'
                : 'bg-zinc-800 border-zinc-700 text-zinc-300 hover:bg-zinc-700'
            }`}
          >
            <RefreshCw className={`w-3.5 h-3.5 ${isStreaming ? 'animate-spin text-cyan-400' : ''}`} />
            <span>{isStreaming ? 'LIVE TELEMETRY' : 'PAUSED'}</span>
          </button>

          <button
            onClick={onEmergencyStop}
            className={`flex items-center gap-2 px-3.5 py-1.5 text-xs font-mono font-black uppercase tracking-widest rounded-md border transition-all ${
              metrics.emergencyLockdown
                ? 'bg-red-600 text-white border-red-500 animate-pulse glow-crimson'
                : 'bg-red-500/15 border-red-500/40 text-red-300 hover:bg-red-500/30 hover:border-red-500'
            }`}
          >
            <ShieldAlert className="w-4 h-4" />
            <span>{metrics.emergencyLockdown ? 'LOCKDOWN ACTIVE' : 'E-STOP LOCKOUT'}</span>
          </button>
        </div>
      </div>
    </header>
  );
};
