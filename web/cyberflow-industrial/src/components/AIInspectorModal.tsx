import React from 'react';
import { X, BrainCircuit, ShieldAlert, CheckCircle2, ArrowRight, Zap, RefreshCw } from 'lucide-react';

interface AIAnalysisResult {
  title: string;
  summary: string;
  riskLevel: 'LOW' | 'MODERATE' | 'HIGH' | 'CRITICAL';
  insights: string[];
  recommendedActions: string[];
  estimatedTimeframe: string;
}

interface AIInspectorModalProps {
  isOpen: boolean;
  onClose: () => void;
  analysis: AIAnalysisResult | null;
  isLoading: boolean;
  onApplyRecommendations: () => void;
}

export const AIInspectorModal: React.FC<AIInspectorModalProps> = ({
  isOpen,
  onClose,
  analysis,
  isLoading,
  onApplyRecommendations,
}) => {
  if (!isOpen) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/70 backdrop-blur-md">
      <div className="relative w-full max-w-2xl glass-panel-active rounded-2xl border border-[#0ea5e9]/50 shadow-2xl overflow-hidden animate-in fade-in zoom-in-95 duration-200">
        {/* Modal Header */}
        <div className="flex items-center justify-between p-5 border-b border-[#272935] bg-[#191b26]">
          <div className="flex items-center gap-3">
            <div className="p-2 rounded-lg bg-[#0ea5e9]/20 text-[#89ceff] border border-[#0ea5e9]/40">
              <BrainCircuit className="w-5 h-5 animate-pulse" />
            </div>
            <div>
              <h3 className="text-base font-bold text-[#e1e1f1] font-sans">
                Gemini 2.5 Edge-AI Diagnostic Report
              </h3>
              <p className="text-xs font-mono text-[#bec8d2]/60">
                SCADA TELEMETRY NEURAL INFERENCE ENGINE
              </p>
            </div>
          </div>

          <button
            onClick={onClose}
            className="p-1.5 rounded-lg text-[#bec8d2] hover:text-[#e1e1f1] hover:bg-[#272935] transition-colors"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Modal Body */}
        <div className="p-6 space-y-5 max-h-[80vh] overflow-y-auto">
          {isLoading ? (
            <div className="py-12 flex flex-col items-center justify-center space-y-3">
              <RefreshCw className="w-8 h-8 text-[#89ceff] animate-spin" />
              <p className="text-sm font-mono text-[#89ceff]">Analyzing live fluid dynamics & SCADA sensors...</p>
            </div>
          ) : analysis ? (
            <>
              {/* Executive Title & Risk Level */}
              <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 p-4 rounded-xl bg-[#191b26] border border-[#272935]">
                <div>
                  <h4 className="text-base font-bold text-[#e1e1f1] font-sans">{analysis.title}</h4>
                  <p className="text-xs font-mono text-[#bec8d2]/70 mt-1">{analysis.summary}</p>
                </div>

                <span
                  className={`px-3 py-1 rounded-lg text-xs font-mono font-bold uppercase border flex-shrink-0 ${
                    analysis.riskLevel === 'CRITICAL' || analysis.riskLevel === 'HIGH'
                      ? 'bg-[#EF4444]/20 text-[#ffb4ab] border-[#EF4444]/50'
                      : 'bg-[#0ea5e9]/20 text-[#89ceff] border-[#0ea5e9]/40'
                  }`}
                >
                  RISK: {analysis.riskLevel}
                </span>
              </div>

              {/* Engineering Insights */}
              <div className="space-y-2">
                <h5 className="text-xs font-mono font-bold uppercase text-[#89ceff] flex items-center gap-1.5">
                  <Zap className="w-3.5 h-3.5 text-[#89ceff]" />
                  <span>Hydraulic Observations & Signal Intelligence:</span>
                </h5>
                <ul className="space-y-2">
                  {analysis.insights.map((insight, idx) => (
                    <li key={idx} className="text-xs font-sans text-[#bec8d2] flex items-start gap-2 bg-[#191b26]/50 p-2.5 rounded-lg border border-[#272935]">
                      <span className="text-[#89ceff] font-mono">•</span>
                      <span>{insight}</span>
                    </li>
                  ))}
                </ul>
              </div>

              {/* Recommended Actions */}
              <div className="space-y-2">
                <h5 className="text-xs font-mono font-bold uppercase text-[#4edea3] flex items-center gap-1.5">
                  <CheckCircle2 className="w-3.5 h-3.5 text-[#4edea3]" />
                  <span>Prescriptive SCADA Operator Actions:</span>
                </h5>
                <ul className="space-y-2">
                  {analysis.recommendedActions.map((act, idx) => (
                    <li key={idx} className="text-xs font-sans text-[#e1e1f1] flex items-start gap-2 bg-[#00b17b]/10 p-2.5 rounded-lg border border-[#00b17b]/30">
                      <ArrowRight className="w-4 h-4 text-[#4edea3] flex-shrink-0 mt-0.5" />
                      <span>{act}</span>
                    </li>
                  ))}
                </ul>
              </div>

              <div className="text-xs font-mono text-[#bec8d2]/60 pt-2 border-t border-[#272935]">
                TIMEFRAME: <span className="text-[#e1e1f1]">{analysis.estimatedTimeframe}</span>
              </div>
            </>
          ) : null}
        </div>

        {/* Modal Footer */}
        <div className="p-4 border-t border-[#272935] bg-[#191b26] flex items-center justify-between gap-3">
          <button
            onClick={onClose}
            className="px-4 py-2 rounded-lg bg-[#272935] text-[#bec8d2] text-xs font-mono font-bold hover:bg-[#323440] transition-colors"
          >
            DISMISS
          </button>

          {analysis && (
            <button
              onClick={() => {
                onApplyRecommendations();
                onClose();
              }}
              className="px-5 py-2 rounded-lg bg-gradient-to-r from-[#0ea5e9] to-[#3131c0] text-white text-xs font-mono font-bold uppercase tracking-wider hover:brightness-110 transition-all flex items-center gap-2"
            >
              <ShieldAlert className="w-4 h-4 text-[#89ceff]" />
              <span>APPLY ACTION PLAN NOW</span>
            </button>
          )}
        </div>
      </div>
    </div>
  );
};
