import React from 'react';
import { Sliders, Power, ShieldAlert, CheckCircle2, RotateCcw, Cpu, Lock } from 'lucide-react';
import { ValveNode, ValveStatus } from '../types';

interface ValveControlProps {
  valves: ValveNode[];
  onUpdateValvePercentage: (id: string, percentage: number) => void;
  onToggleValveMode: (id: string) => void;
  onToggleValveStatus: (id: string, newStatus: ValveStatus) => void;
  onApplyPreset: (type: 'OPEN_ALL' | 'CLOSE_ALL' | 'BALANCED') => void;
  emergencyLockdown: boolean;
}

export const ValveControl: React.FC<ValveControlProps> = ({
  valves,
  onUpdateValvePercentage,
  onToggleValveMode,
  onToggleValveStatus,
  onApplyPreset,
  emergencyLockdown,
}) => {
  return (
    <div className="space-y-6">
      {/* Header & Quick Preset Bar */}
      <div className="glass-panel p-5 rounded-2xl border border-[#272935] flex flex-col md:flex-row items-start md:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <h2 className="text-xl font-bold text-[#e1e1f1] font-sans">
              Pneumatic & Motorized Valve Matrix
            </h2>
            <span className="px-2 py-0.5 text-[10px] font-mono bg-[#3131c0]/30 text-[#c0c1ff] border border-[#3131c0]/50 rounded">
              6 SCADA NODES
            </span>
          </div>
          <p className="text-xs text-[#bec8d2]/70 font-sans mt-0.5">
            Direct edge actuator setpoint positioning with safety pressure interlocks.
          </p>
        </div>

        {/* Presets */}
        <div className="flex items-center gap-2 flex-wrap">
          <button
            onClick={() => onApplyPreset('BALANCED')}
            disabled={emergencyLockdown}
            className="px-3 py-1.5 rounded-lg bg-[#272935] border border-[#3e4850] text-[#bec8d2] text-xs font-mono font-medium hover:text-[#e1e1f1] hover:bg-[#323440] transition-all flex items-center gap-1.5 disabled:opacity-50"
          >
            <RotateCcw className="w-3.5 h-3.5 text-[#89ceff]" />
            <span>BALANCED FLOW (80%)</span>
          </button>
          <button
            onClick={() => onApplyPreset('OPEN_ALL')}
            disabled={emergencyLockdown}
            className="px-3 py-1.5 rounded-lg bg-[#0ea5e9]/20 border border-[#0ea5e9]/40 text-[#89ceff] text-xs font-mono font-medium hover:bg-[#0ea5e9]/30 transition-all flex items-center gap-1.5 disabled:opacity-50"
          >
            <CheckCircle2 className="w-3.5 h-3.5 text-[#4edea3]" />
            <span>FULL OPEN</span>
          </button>
          <button
            onClick={() => onApplyPreset('CLOSE_ALL')}
            className="px-3 py-1.5 rounded-lg bg-[#EF4444]/20 border border-[#EF4444]/40 text-[#ffb4ab] text-xs font-mono font-medium hover:bg-[#EF4444]/30 transition-all flex items-center gap-1.5"
          >
            <Power className="w-3.5 h-3.5 text-[#EF4444]" />
            <span>ISOLATE / CLOSE ALL</span>
          </button>
        </div>
      </div>

      {/* Emergency Lockdown Notice Banner if active */}
      {emergencyLockdown && (
        <div className="bg-[#EF4444]/15 border-2 border-[#EF4444] rounded-xl p-4 flex items-center gap-3 text-xs font-mono text-[#ffb4ab]">
          <ShieldAlert className="w-6 h-6 text-[#EF4444] animate-bounce flex-shrink-0" />
          <div>
            <span className="font-bold text-white uppercase block">SAFETY INTERLOCK SAFETY LOCKOUT IS ACTIVE</span>
            All motorized actuators locked in failsafe close state. Unlock system via Mission Control header to resume manual setpoints.
          </div>
        </div>
      )}

      {/* Valve Cards Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5">
        {valves.map((valve) => {
          const isOpen = valve.openPercentage > 0;
          const isFullOpen = valve.openPercentage >= 95;
          const isClosed = valve.openPercentage === 0;

          return (
            <div
              key={valve.id}
              className={`glass-panel rounded-2xl p-5 border transition-all duration-300 relative overflow-hidden ${
                emergencyLockdown
                  ? 'border-[#EF4444]/50 bg-[#11131d]/90'
                  : isOpen
                  ? 'border-[#0ea5e9]/30 hover:border-[#0ea5e9]/60'
                  : 'border-[#272935]'
              }`}
            >
              {/* Top Accent line */}
              <div
                className={`absolute top-0 left-0 right-0 h-1 transition-all ${
                  isClosed
                    ? 'bg-[#3e4850]'
                    : isFullOpen
                    ? 'bg-[#4edea3]'
                    : 'bg-[#0ea5e9]'
                }`}
              />

              {/* Valve Identifier Header */}
              <div className="flex items-start justify-between gap-2 mb-3">
                <div>
                  <div className="flex items-center gap-2">
                    <span className="text-sm font-bold font-mono text-[#89ceff]">{valve.id}</span>
                    <span className="px-1.5 py-0.5 text-[9px] font-mono rounded bg-[#272935] text-[#bec8d2]">
                      {valve.actuatorType}
                    </span>
                  </div>
                  <h3 className="text-sm font-semibold text-[#e1e1f1] font-sans mt-0.5">{valve.name}</h3>
                  <span className="text-[11px] font-mono text-[#bec8d2]/60 block">{valve.zone}</span>
                </div>

                {/* Status Badge */}
                <div className="flex flex-col items-end gap-1">
                  <span
                    className={`px-2 py-0.5 text-[10px] font-mono font-bold rounded uppercase border ${
                      isClosed
                        ? 'bg-[#272935] text-[#bec8d2] border-[#3e4850]'
                        : isFullOpen
                        ? 'bg-[#00b17b]/20 text-[#4edea3] border-[#00b17b]/40'
                        : 'bg-[#0ea5e9]/20 text-[#89ceff] border-[#0ea5e9]/40'
                    }`}
                  >
                    {valve.status}
                  </span>
                  <button
                    onClick={() => onToggleValveMode(valve.id)}
                    disabled={emergencyLockdown}
                    className={`text-[10px] font-mono px-1.5 py-0.5 rounded border transition-colors ${
                      valve.mode === 'AUTO'
                        ? 'bg-[#3131c0]/20 text-[#c0c1ff] border-[#3131c0]/40'
                        : 'bg-[#272935] text-[#bec8d2] border-[#3e4850]'
                    }`}
                  >
                    {valve.mode} MODE
                  </button>
                </div>
              </div>

              {/* Valve Real-time Readouts */}
              <div className="grid grid-cols-2 gap-2 my-4 bg-[#191b26] p-3 rounded-xl border border-[#272935] text-xs font-mono">
                <div>
                  <span className="text-[10px] text-[#bec8d2]/50 uppercase block">Flow Through</span>
                  <span className="text-sm font-bold text-[#89ceff]">{valve.flowRate} L/min</span>
                </div>
                <div>
                  <span className="text-[10px] text-[#bec8d2]/50 uppercase block">In-line Pressure</span>
                  <span className="text-sm font-bold text-[#c0c1ff]">{valve.pressure} Bar</span>
                </div>
              </div>

              {/* Position Percentage Gauge */}
              <div className="space-y-2">
                <div className="flex items-center justify-between text-xs font-mono">
                  <span className="text-[#bec8d2]/70 uppercase text-[10px]">Actuator Position</span>
                  <span className="font-bold text-[#e1e1f1]">{valve.openPercentage}% OPEN</span>
                </div>

                <div className="relative">
                  <input
                    type="range"
                    min="0"
                    max="100"
                    step="5"
                    disabled={emergencyLockdown || valve.mode === 'AUTO'}
                    value={valve.openPercentage}
                    onChange={(e) => onUpdateValvePercentage(valve.id, parseInt(e.target.value, 10))}
                    className="w-full h-2.5 bg-[#272935] rounded-lg appearance-none cursor-pointer accent-[#0ea5e9] disabled:opacity-50"
                  />
                  {valve.mode === 'AUTO' && !emergencyLockdown && (
                    <div className="absolute inset-0 bg-[#11131d]/60 backdrop-blur-[1px] flex items-center justify-center rounded-lg pointer-events-none">
                      <span className="text-[10px] font-mono text-[#89ceff] flex items-center gap-1">
                        <Cpu className="w-3 h-3 animate-pulse" />
                        AUTO SCADA CONTROL
                      </span>
                    </div>
                  )}
                  {emergencyLockdown && (
                    <div className="absolute inset-0 bg-[#EF4444]/20 backdrop-blur-[1px] flex items-center justify-center rounded-lg pointer-events-none">
                      <span className="text-[10px] font-mono text-[#ffb4ab] flex items-center gap-1 font-bold">
                        <Lock className="w-3 h-3 text-[#EF4444]" />
                        LOCKDOWN OVERRIDE
                      </span>
                    </div>
                  )}
                </div>
              </div>

              {/* Toggle Buttons Bar */}
              <div className="mt-4 pt-3 border-t border-[#272935] flex items-center justify-between">
                <button
                  onClick={() =>
                    onToggleValveStatus(
                      valve.id,
                      valve.openPercentage > 0 ? 'CLOSED' : 'OPEN'
                    )
                  }
                  disabled={emergencyLockdown}
                  className={`w-full py-1.5 px-3 rounded-lg font-mono text-xs font-semibold uppercase tracking-wider transition-all flex items-center justify-center gap-1.5 ${
                    valve.openPercentage > 0
                      ? 'bg-[#272935] text-[#bec8d2] hover:bg-[#EF4444]/20 hover:text-[#ffb4ab] hover:border-[#EF4444]/40 border border-[#3e4850]'
                      : 'bg-[#0ea5e9]/20 text-[#89ceff] border border-[#0ea5e9]/40 hover:bg-[#0ea5e9]/30'
                  }`}
                >
                  <Power className="w-3.5 h-3.5" />
                  <span>{valve.openPercentage > 0 ? 'CLOSE VALVE' : 'OPEN VALVE'}</span>
                </button>
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
};
