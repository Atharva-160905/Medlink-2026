import { useState, useRef, useEffect } from 'react'
import {
  X,
  Send,
  Loader2,
  ShieldCheck,
  FileText,
  Stethoscope,
  RefreshCw,
  BookOpen,
  Sparkles,
  UserCheck,
  AlertCircle
} from 'lucide-react'
import { explainMedicalTerm, askRecordsRag } from '../lib/ai'
import Logo from './Logo'

const DEFAULT_WELCOME_BY_MODE = {
  patientRecords: {
    role: 'bot',
    text: "Hello! Ask me anything across your uploaded lab reports and prescriptions (e.g., 'Compare my Hemoglobin across reports' or 'What medications were prescribed for me?').",
  },
  doctorCopilot: (name) => ({
    role: 'bot',
    text: `Clinical Copilot scoped strictly to ${name}. Ask for abnormal trends, past prescriptions issued by you, or key findings across uploaded reports.`,
  }),
  glossary: {
    role: 'bot',
    text: "Hello! Ask me to explain any medical term, lab biomarker, or clinical abbreviation in plain language (e.g., 'What is LDL?' or 'Explain HbA1c').",
  },
}

export default function MedicalChatbot({
  userRole = 'patient',
  patientContext = null, // { id, fullName, publicId } when doctor has a patient chart open
  unindexedCount = 0,
  syncingRecords = false,
  onSyncRecords = null,
  onOpenCitation = null,
  openSignal = 0,
}) {
  const isDoctor = userRole === 'doctor'
  const canUseRecordsRag = !isDoctor || Boolean(patientContext?.id)

  const [isOpen, setIsOpen] = useState(false)
  const [mode, setMode] = useState(() => (canUseRecordsRag ? 'records' : 'glossary'))
  const [input, setInput] = useState('')
  const [loadingScope, setLoadingScope] = useState(null)
  const [conversations, setConversations] = useState({})

  const messagesEndRef = useRef(null)
  const activeScopeRef = useRef('')
  const lastSignalRef = useRef(openSignal)

  // Compute unique conversation scope key so patient charts & modes never mix
  const effectiveMode = canUseRecordsRag ? mode : 'glossary'
  const scopeKey =
    effectiveMode === 'glossary'
      ? 'glossary'
      : isDoctor
        ? `doctor-chart:${patientContext.id}`
        : 'patient-records'

  useEffect(() => {
    activeScopeRef.current = scopeKey
  }, [scopeKey])

  // Automatically lock/unlock doctor copilot when switching patients or leaving chart
  useEffect(() => {
    if (isDoctor && patientContext?.id) {
      setMode('records')
    } else if (isDoctor && !patientContext?.id) {
      setMode('glossary')
    }
  }, [isDoctor, patientContext?.id])

  // Allow external trigger button (e.g. "Chart Copilot" in Doctor header) to open directly
  useEffect(() => {
    if (openSignal > 0 && openSignal !== lastSignalRef.current) {
      lastSignalRef.current = openSignal
      if (canUseRecordsRag) setMode('records')
      setIsOpen(true)
    }
  }, [openSignal, canUseRecordsRag])

  const getWelcomeMessage = () => {
    if (effectiveMode === 'glossary') return DEFAULT_WELCOME_BY_MODE.glossary
    if (isDoctor && patientContext?.fullName) {
      return DEFAULT_WELCOME_BY_MODE.doctorCopilot(patientContext.fullName)
    }
    return DEFAULT_WELCOME_BY_MODE.patientRecords
  }

  const currentMessages = conversations[scopeKey] || [getWelcomeMessage()]
  const isLoading = loadingScope === scopeKey

  useEffect(() => {
    if (isOpen) {
      messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
    }
  }, [isOpen, currentMessages.length, isLoading])

  const sendQuery = async (queryText) => {
    if (!queryText?.trim() || isLoading) return

    const userText = queryText.trim()
    const requestScopeKey = scopeKey
    const requestMode = effectiveMode
    const requestPatientId = isDoctor ? patientContext?.id || null : null
    const existingHistory = (conversations[requestScopeKey] || []).slice(-6)

    setInput('')
    setConversations((prev) => {
      const base = prev[requestScopeKey] || [getWelcomeMessage()]
      return {
        ...prev,
        [requestScopeKey]: [...base, { role: 'user', text: userText }],
      }
    })
    setLoadingScope(requestScopeKey)

    try {
      if (requestMode === 'glossary') {
        const answer = await explainMedicalTerm(userText)
        if (activeScopeRef.current !== requestScopeKey) return

        setConversations((prev) => ({
          ...prev,
          [requestScopeKey]: [
            ...(prev[requestScopeKey] || []),
            { role: 'bot', text: answer },
          ],
        }))
      } else {
        const result = await askRecordsRag({
          query: userText,
          patientId: requestPatientId,
          history: existingHistory.map((m) => ({ role: m.role, text: m.text })),
        })
        if (activeScopeRef.current !== requestScopeKey) return

        setConversations((prev) => ({
          ...prev,
          [requestScopeKey]: [
            ...(prev[requestScopeKey] || []),
            {
              role: 'bot',
              text: result.text || 'No response received.',
              citations: result.citations || [],
              unindexedCount: result.unindexedCount || 0,
            },
          ],
        }))
      }
    } catch (err) {
      if (activeScopeRef.current !== requestScopeKey) return
      const errMsg = err?.message || "I couldn't process that request right now. Please try again."
      setConversations((prev) => ({
        ...prev,
        [requestScopeKey]: [
          ...(prev[requestScopeKey] || []),
          { role: 'bot', text: errMsg, isError: true },
        ],
      }))
    } finally {
      setLoadingScope((prev) => (prev === requestScopeKey ? null : prev))
    }
  }

  const handleSend = (e) => {
    e.preventDefault()
    sendQuery(input)
  }

  return (
    <div className="fixed bottom-4 right-4 sm:bottom-6 sm:right-6 z-50 font-sans">
      {/* Floating Trigger Button */}
      {!isOpen && (
        <button
          onClick={() => setIsOpen(true)}
          className="group flex items-center gap-2.5 bg-slate-900 hover:bg-slate-800 text-white pl-2.5 pr-4 py-2.5 rounded-full shadow-xl shadow-slate-900/25 border border-slate-700/60 transition-all hover:scale-105 active:scale-95 cursor-pointer"
          title="Ask MedLink AI"
        >
          <Logo size={24} showWordmark={false} light={true} />
          <span className="text-xs font-semibold leading-tight tracking-tight">
            {isDoctor && patientContext ? 'Patient AI Copilot' : 'Ask MedLink AI'}
          </span>
        </button>
      )}

      {/* Chat Dialog */}
      {isOpen && (
        <div className="bg-white rounded-2xl shadow-2xl w-[calc(100vw-2rem)] sm:w-[410px] max-w-[410px] h-[520px] sm:h-[560px] max-h-[84vh] flex flex-col border border-slate-200 overflow-hidden animate-in fade-in slide-in-from-bottom-4 zoom-in-95 duration-200">
          {/* Clinical Header */}
          <div className="bg-slate-900 text-white p-3.5 sm:p-4 border-b border-slate-800 space-y-2.5">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2.5 min-w-0">
                <Logo size={26} showWordmark={false} light={true} />
                <div className="min-w-0">
                  <h3 className="text-xs sm:text-sm font-bold tracking-tight truncate">
                    {isDoctor ? 'MedLink Clinical Copilot' : 'MedLink AI Assistant'}
                  </h3>
                  <p className="text-[10px] sm:text-[11px] text-slate-400 truncate">
                    {effectiveMode === 'records'
                      ? isDoctor && patientContext
                        ? `Scoped to ${patientContext.fullName}`
                        : 'Grounded in your uploaded records'
                      : 'Plain-English medical terminology'}
                  </p>
                </div>
              </div>
              <button
                onClick={() => setIsOpen(false)}
                className="p-1.5 text-slate-400 hover:text-white hover:bg-slate-800 rounded-lg transition-colors cursor-pointer flex-shrink-0"
                title="Close Assistant"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {/* Mode Toggle & Active Patient Isolation Indicator */}
            <div className="flex items-center justify-between gap-2">
              <div className="inline-flex bg-slate-800 p-0.5 rounded-lg border border-slate-700/70">
                {canUseRecordsRag && (
                  <button
                    type="button"
                    onClick={() => setMode('records')}
                    className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-semibold transition-all cursor-pointer ${
                      effectiveMode === 'records'
                        ? 'bg-teal-600 text-white shadow-xs'
                        : 'text-slate-300 hover:text-white'
                    }`}
                  >
                    <Sparkles className="h-3 w-3" />
                    <span>{isDoctor ? 'Patient Records' : 'My Records AI'}</span>
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setMode('glossary')}
                  className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-semibold transition-all cursor-pointer ${
                    effectiveMode === 'glossary'
                      ? 'bg-slate-700 text-white shadow-xs'
                      : 'text-slate-300 hover:text-white'
                  }`}
                >
                  <BookOpen className="h-3 w-3" />
                  <span>Medical Terms</span>
                </button>
              </div>

              {isDoctor && patientContext?.publicId && effectiveMode === 'records' && (
                <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-emerald-950/80 border border-emerald-700/60 text-emerald-300 text-[10px] font-mono truncate max-w-[140px]">
                  <UserCheck className="h-3 w-3 flex-shrink-0" />
                  <span className="truncate">ID: {patientContext.publicId}</span>
                </span>
              )}
            </div>
          </div>

          {/* Unindexed Records Sync Banner */}
          {effectiveMode === 'records' && unindexedCount > 0 && (
            <div className="px-3.5 py-2 bg-amber-50 border-b border-amber-200 flex items-center justify-between gap-2 text-[11px] text-amber-800">
              <span className="truncate">
                <strong>{unindexedCount}</strong> record(s) waiting for AI indexing
              </span>
              {onSyncRecords && (
                <button
                  type="button"
                  onClick={onSyncRecords}
                  disabled={syncingRecords}
                  className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-amber-200/80 hover:bg-amber-300/80 text-amber-950 font-semibold transition-colors disabled:opacity-50 cursor-pointer flex-shrink-0"
                >
                  <RefreshCw className={`h-3 w-3 ${syncingRecords ? 'animate-spin' : ''}`} />
                  <span>{syncingRecords ? 'Syncing...' : 'Sync'}</span>
                </button>
              )}
            </div>
          )}

          {/* Doctor Roster Notice when no patient selected */}
          {isDoctor && !patientContext && (
            <div className="px-3.5 py-2 bg-slate-100 border-b border-slate-200 text-[11px] text-slate-600">
              Open any active patient chart to ask AI across that patient&apos;s medical records.
            </div>
          )}

          {/* Chat Messages */}
          <div data-lenis-prevent className="flex-1 overflow-y-auto p-3.5 sm:p-4 bg-[#F8FAFC] space-y-3">
            {currentMessages.map((msg, idx) => (
              <div
                key={idx}
                className={`flex flex-col ${msg.role === 'user' ? 'items-end' : 'items-start'}`}
              >
                <div
                  className={`max-w-[88%] rounded-2xl px-3.5 py-2.5 text-xs sm:text-sm leading-relaxed whitespace-pre-wrap ${
                    msg.role === 'user'
                      ? 'bg-slate-900 text-white rounded-br-xs shadow-sm font-medium'
                      : msg.isError
                        ? 'bg-red-50 border border-red-200 text-red-700 rounded-bl-xs'
                        : 'bg-white border border-slate-200/90 text-slate-800 rounded-bl-xs shadow-xs'
                  }`}
                >
                  {msg.isError && <AlertCircle className="inline h-3.5 w-3.5 mr-1.5 -mt-0.5" />}
                  {msg.text}
                </div>

                {/* Clickable Source Citations */}
                {msg.role === 'bot' && msg.citations && msg.citations.length > 0 && (
                  <div className="flex flex-wrap gap-1.5 mt-1.5 max-w-[92%]">
                    {msg.citations.map((cit, cIdx) => (
                      <button
                        key={cIdx}
                        type="button"
                        onClick={() => onOpenCitation && onOpenCitation(cit)}
                        className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-teal-50 hover:bg-teal-100 border border-teal-200 text-teal-800 text-[10px] font-semibold transition-colors cursor-pointer"
                        title={`Open ${cit.title} (${cit.date})`}
                      >
                        {cit.sourceType === 'prescription' ? (
                          <Stethoscope className="h-2.5 w-2.5 flex-shrink-0" />
                        ) : (
                          <FileText className="h-2.5 w-2.5 flex-shrink-0" />
                        )}
                        <span className="truncate max-w-[160px]">{cit.title}</span>
                        {cit.date && cit.date !== 'Unknown Date' && (
                          <span className="text-teal-600/80 font-mono">• {cit.date}</span>
                        )}
                      </button>
                    ))}
                  </div>
                )}

                {msg.role === 'bot' && !msg.isError && idx === currentMessages.length - 1 && !isLoading && (
                  <span className="text-[10px] text-slate-400 mt-1 pl-1 flex items-center gap-1">
                    <ShieldCheck className="h-2.5 w-2.5 text-emerald-600" />
                    {effectiveMode === 'records'
                      ? isDoctor
                        ? 'Grounded in verified patient chart records'
                        : 'Educational summary from your records • Not a diagnosis'
                      : 'For understanding only • Not diagnostic advice'}
                  </span>
                )}
              </div>
            ))}

            {isLoading && (
              <div className="flex justify-start">
                <div className="bg-white border border-slate-200 rounded-2xl rounded-bl-xs px-3.5 py-2.5 shadow-xs flex items-center gap-2">
                  <Loader2 className="animate-spin text-teal-600" size={14} />
                  <span className="text-xs text-slate-500 font-medium">
                    {effectiveMode === 'records'
                      ? 'Searching medical records...'
                      : 'Looking up clinical term...'}
                  </span>
                </div>
              </div>
            )}
            <div ref={messagesEndRef} />
          </div>

          {/* Input Box */}
          <form
            onSubmit={handleSend}
            className="p-3 border-t border-slate-100 bg-white flex gap-2 items-center"
          >
            <input
              type="text"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              placeholder={
                effectiveMode === 'records'
                  ? isDoctor
                    ? `Ask about ${patientContext?.fullName?.split(' ')[0] || 'patient'}'s chart...`
                    : 'Ask across your reports & prescriptions...'
                  : 'Ask about a medical term...'
              }
              className="flex-1 border border-slate-200 bg-slate-50 rounded-xl px-3.5 py-2 text-xs sm:text-sm focus:outline-none focus:border-slate-900 transition-colors font-medium text-slate-800 placeholder:text-slate-400"
            />
            <button
              type="submit"
              disabled={isLoading || !input.trim()}
              className="bg-slate-900 hover:bg-slate-800 disabled:bg-slate-200 disabled:text-slate-400 disabled:cursor-not-allowed text-white p-2.5 rounded-xl transition-all shadow-sm active:scale-95 flex-shrink-0 cursor-pointer"
              title="Send"
            >
              <Send size={15} />
            </button>
          </form>
        </div>
      )}
    </div>
  )
}
