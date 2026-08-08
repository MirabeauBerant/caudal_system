import React, { useState } from 'react';
import { BellRing, AlertOctagon, AlertTriangle, CheckCircle, Check, Filter } from 'lucide-react';
import { AlarmItem } from '../types';

interface AlarmsLogsProps {
  alarms: AlarmItem[];
  onAcknowledgeAlarm: (id: string) => void;
  onClearAcknowledged: () => void;
  onAddLogEntry: (message: string) => void;
}

export const AlarmsLogs: React.FC<AlarmsLogsProps> = ({
  alarms,
  onAcknowledgeAlarm,
  onClearAcknowledged,
  onAddLogEntry,
}) => {
  const [severityFilter, setSeverityFilter] = useState<'ALL' | 'CRITICAL' | 'WARNING' | 'INFO'>('ALL');
  const [newNote, setNewNote] = useState('');

  const filteredAlarms = alarms.filter((a) => {
    if (severityFilter === 'ALL') return true;
    return a.severity === severityFilter;
  });

  const handleAddNote = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newNote.trim()) return;
    onAddLogEntry(newNote.trim());
    setNewNote('');
  };

  return (
    <div className="space-y-6">
      {/* Header & Filter Bar */}
      <div className="glass-panel p-5 rounded-2xl border border-[#272935] flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <BellRing className="w-5 h-5 text-[#89ceff]" />
            <h2 className="text-xl font-bold text-[#e1e1f1] font-sans">
              SCADA Alarm Feed & Operator Audit Log
            </h2>
          </div>
          <p className="text-xs text-[#bec8d2]/70 font-sans mt-0.5">
            Real-time event sequence logger, pressure trip alarms, and operator action trail.
          </p>
        </div>

        <div className="flex items-center gap-2 flex-wrap">
          <div className="flex items-center bg-[#191b26] p-1 rounded-lg border border-[#272935] text-xs font-mono">
            <Filter className="w-3.5 h-3.5 text-[#bec8d2]/60 ml-2 mr-1" />
            {(['ALL', 'CRITICAL', 'WARNING', 'INFO'] as const).map((sev) => (
              <button
                key={sev}
                onClick={() => setSeverityFilter(sev)}
                className={`px-2.5 py-1 rounded-md transition-all ${
                  severityFilter === sev
                    ? 'bg-[#0ea5e9] text-white font-bold'
                    : 'text-[#bec8d2] hover:text-[#e1e1f1]'
                }`}
              >
                {sev}
              </button>
            ))}
          </div>

          <button
            onClick={onClearAcknowledged}
            className="px-3 py-1.5 rounded-lg bg-[#272935] border border-[#3e4850] text-[#bec8d2] text-xs font-mono font-medium hover:text-[#e1e1f1] hover:bg-[#323440] transition-all"
          >
            CLEAR ACKNOWLEDGED
          </button>
        </div>
      </div>

      {/* Manual Operator Log Note Entry */}
      <form onSubmit={handleAddNote} className="glass-panel p-4 rounded-xl border border-[#272935] flex gap-3">
        <input
          type="text"
          placeholder="Type operator log entry or shift handover note..."
          value={newNote}
          onChange={(e) => setNewNote(e.target.value)}
          className="flex-1 bg-[#191b26] border border-[#3e4850] rounded-lg px-3.5 py-2 text-xs font-mono text-[#e1e1f1] placeholder-[#88929b] focus:outline-none focus:border-[#0ea5e9]"
        />
        <button
          type="submit"
          className="px-4 py-2 rounded-lg bg-[#0ea5e9] text-white text-xs font-mono font-bold uppercase tracking-wider hover:brightness-110 transition-all"
        >
          LOG EVENT
        </button>
      </form>

      {/* Alarms Table */}
      <div className="glass-panel rounded-2xl border border-[#272935] overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs font-mono">
            <thead className="bg-[#191b26] text-[#bec8d2]/70 uppercase border-b border-[#272935]">
              <tr>
                <th className="p-3.5">Severity</th>
                <th className="p-3.5">Timestamp</th>
                <th className="p-3.5">Code / Source</th>
                <th className="p-3.5">Event Message</th>
                <th className="p-3.5 text-right">Action</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#272935]">
              {filteredAlarms.length > 0 ? (
                filteredAlarms.map((alm) => {
                  const isCrit = alm.severity === 'CRITICAL';
                  const isWarn = alm.severity === 'WARNING';

                  return (
                    <tr
                      key={alm.id}
                      className={`hover:bg-[#1d1f2a]/60 transition-colors ${
                        !alm.acknowledged && isCrit ? 'bg-[#EF4444]/10' : ''
                      }`}
                    >
                      <td className="p-3.5">
                        <span
                          className={`px-2 py-0.5 rounded text-[10px] font-bold border flex items-center gap-1 w-fit ${
                            isCrit
                              ? 'bg-[#EF4444]/20 text-[#ffb4ab] border-[#EF4444]/50 animate-pulse'
                              : isWarn
                              ? 'bg-[#0ea5e9]/20 text-[#89ceff] border-[#0ea5e9]/40'
                              : 'bg-[#00b17b]/20 text-[#4edea3] border-[#00b17b]/40'
                          }`}
                        >
                          {isCrit && <AlertOctagon className="w-3 h-3 text-[#EF4444]" />}
                          {isWarn && <AlertTriangle className="w-3 h-3 text-[#89ceff]" />}
                          {!isCrit && !isWarn && <CheckCircle className="w-3 h-3 text-[#4edea3]" />}
                          <span>{alm.severity}</span>
                        </span>
                      </td>

                      <td className="p-3.5 text-[#bec8d2]">{alm.timestamp}</td>

                      <td className="p-3.5 font-bold text-[#89ceff]">
                        {alm.code} <span className="text-[#bec8d2]/50 font-normal">({alm.source})</span>
                      </td>

                      <td className="p-3.5 text-[#e1e1f1] font-sans">{alm.message}</td>

                      <td className="p-3.5 text-right">
                        {alm.acknowledged ? (
                          <span className="text-[#4edea3] text-[11px] flex items-center gap-1 justify-end">
                            <Check className="w-3.5 h-3.5" /> ACKNOWLEDGED
                          </span>
                        ) : (
                          <button
                            onClick={() => onAcknowledgeAlarm(alm.id)}
                            className="px-2.5 py-1 rounded bg-[#0ea5e9]/20 border border-[#0ea5e9]/40 text-[#89ceff] hover:bg-[#0ea5e9]/30 transition-all text-[11px]"
                          >
                            ACKNOWL.
                          </button>
                        )}
                      </td>
                    </tr>
                  );
                })
              ) : (
                <tr>
                  <td colSpan={5} className="p-8 text-center text-[#bec8d2]/50">
                    No alarms or events matching filter criteria.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
