import React, { useEffect, useRef, useState } from 'react'
import { MessageSquare, X, Send } from 'lucide-react'

interface KimiMessage {
  id: string
  role: 'user' | 'assistant'
  content: string
}

export default function KimiWidget() {
  const [open, setOpen] = useState(false)
  const [messages, setMessages] = useState<KimiMessage[]>([])
  const [input, setInput] = useState('')
  const [sending, setSending] = useState(false)
  const scrollRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollTop = scrollRef.current.scrollHeight
    }
  }, [messages, open])

  const sendMessage = async (text?: string) => {
    const content = (text ?? input).trim()
    if (!content) return
    const userMsg: KimiMessage = { id: crypto.randomUUID(), role: 'user', content }
    setMessages(prev => [...prev, userMsg])
    setInput('')

    try {
      setSending(true)
      const res = await fetch('/api/kimi/chat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ messages: messages.concat(userMsg).map(m => ({ role: m.role, content: m.content })) })
      })

      if (!res.ok || !res.body) {
        throw new Error('Chat error')
      }

      const reader = res.body.getReader()
      const decoder = new TextDecoder()
      let assistantContent = ''
      const assistantId = crypto.randomUUID()
      setMessages(prev => [...prev, { id: assistantId, role: 'assistant', content: '' }])

      while (true) {
        const { value, done } = await reader.read()
        if (done) break
        const chunk = decoder.decode(value)
        assistantContent += chunk
        setMessages(prev => prev.map(m => m.id === assistantId ? { ...m, content: assistantContent } : m))
      }
    } catch (e) {
      setMessages(prev => [...prev, { id: crypto.randomUUID(), role: 'assistant', content: 'Lo siento, hubo un problema al responder.' }])
    } finally {
      setSending(false)
    }
  }

  return (
    <div className="fixed bottom-4 right-4 z-50">
      {/* Toggle button */}
      {!open && (
        <button
          onClick={() => setOpen(true)}
          className="bg-cultivo-600 hover:bg-cultivo-700 text-white rounded-full p-4 shadow-lg focus:outline-none focus:ring-2 focus:ring-cultivo-500"
          aria-label="Abrir asistente Kimi"
          title="Abrir asistente Kimi"
        >
          <MessageSquare className="h-6 w-6" />
        </button>
      )}

      {/* Panel */}
      {open && (
        <div className="w-[92vw] sm:w-96 h-[70vh] sm:h-[60vh] bg-white rounded-xl shadow-2xl border border-gray-200 flex flex-col">
          {/* Header */}
          <div className="flex items-center justify-between px-4 py-3 bg-gradient-to-r from-cultivo-600 to-lima-500 text-white rounded-t-xl">
            <div>
              <h3 className="font-semibold">Kimi • Asistente</h3>
              <p className="text-xs opacity-90">Proactivo, no intrusivo y seguro</p>
            </div>
            <button
              onClick={() => setOpen(false)}
              className="p-2 hover:bg-white/20 rounded-lg"
              aria-label="Cerrar asistente"
              title="Cerrar"
            >
              <X className="h-5 w-5" />
            </button>
          </div>

          {/* Messages */}
          <div ref={scrollRef} className="flex-1 overflow-y-auto p-3 space-y-3">
            {messages.length === 0 && (
              <div className="text-center text-gray-500 text-sm mt-6">
                Sugerencias: “¿Cuántos pallets en cámara?”, “Recomendaciones para liberar cámaras”, “Imprimir etiquetas de lotes recientes”.
              </div>
            )}
            {messages.map(m => (
              <div key={m.id} className={`flex ${m.role === 'user' ? 'justify-end' : 'justify-start'}`}>
                <div className={`max-w-[85%] px-3 py-2 rounded-lg text-sm ${m.role === 'user' ? 'bg-cultivo-600 text-white' : 'bg-gray-100 text-gray-800'}`}>
                  {m.content}
                </div>
              </div>
            ))}
          </div>

          {/* Input */}
          <div className="p-3 border-t border-gray-200">
            <form
              onSubmit={(e) => { e.preventDefault(); sendMessage(); }}
              className="flex items-center space-x-2"
            >
              <input
                value={input}
                onChange={(e) => setInput(e.target.value)}
                placeholder="Escribe tu pregunta..."
                className="flex-1 border border-gray-300 rounded-lg px-3 py-2 focus:ring-2 focus:ring-cultivo-500 focus:border-cultivo-500 text-sm"
              />
              <button
                type="submit"
                disabled={sending || !input.trim()}
                className="bg-cultivo-600 hover:bg-cultivo-700 disabled:bg-gray-300 text-white px-3 py-2 rounded-lg flex items-center"
                aria-label="Enviar"
                title="Enviar"
              >
                <Send className="h-4 w-4" />
              </button>
            </form>
          </div>
        </div>
      )}
    </div>
  )
}
