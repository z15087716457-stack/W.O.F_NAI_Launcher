// Projects outgoing request context for dual-mode thinking retention in story_gm.
// Never mutates persisted Pi session entries or active in-turn thinking chains
// (preserving thinking + signature before tool_use within the current turn so
// Anthropic/OpenAI/Gemini extended-thinking protocols remain strictly valid).

const thinkingTypes = new Set(['thinking', 'redacted_thinking']);

export function stripHistoricalThinking(context, keepThinkingHistory) {
  if (keepThinkingHistory !== false || !Array.isArray(context?.messages)) {
    return context;
  }
  const messages = context.messages;
  let lastUserIndex = -1;
  for (let i = messages.length - 1; i >= 0; i--) {
    if (messages[i]?.role === 'user') {
      lastUserIndex = i;
      break;
    }
  }
  if (lastUserIndex <= 0) return context;

  let changed = false;
  const projected = messages.map((message, index) => {
    if (index >= lastUserIndex || message?.role !== 'assistant' || !Array.isArray(message.content)) {
      return message;
    }
    const hasThinking = message.content.some(part => part && thinkingTypes.has(part.type));
    if (!hasThinking) return message;
    const kept = message.content.filter(part => !part || !thinkingTypes.has(part.type));
    changed = true;
    return {
      ...message,
      content: kept.length > 0 ? kept : [{ type: 'text', text: '(continued)' }],
    };
  });

  return changed ? { ...context, messages: projected } : context;
}
