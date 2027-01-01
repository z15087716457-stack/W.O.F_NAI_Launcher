// Display metadata only. Never evaluate the source, run discovery, or change Pi's messages.
import { parse, tokenizer } from 'acorn';

const options = { ecmaVersion: 'latest', allowAwaitOutsideFunction: true, allowReturnOutsideFunction: true };
const limit = 64 * 1024;
const isCode = name => name === 'codemode' || name === 'code_mode' || (typeof name === 'string' && name.endsWith('__codemode'));
const nameOf = token => typeof token?.value === 'string' && /^[\w$-]{1,160}$/.test(token.value)
  ? token.value : null;

// Tokenize unfinished input so strings, comments and regexes cannot inflate the count.
function writingTools(source) {
  const names = new Set(), tail = [];
  try {
    for (const token of tokenizer(source, options)) {
      if (token.type.label === '(') {
        const [key, op, root, prior] = tail;
        const dotted = op?.type.label === '.' && root?.value === 'tools' &&
          root.type.label === 'name' && prior?.type.label !== '.' && nameOf(key);
        const indexed = key?.type.label === ']' && op?.type.label === 'string' &&
          root?.type.label === '[' && prior?.type.label === 'name' && prior.value === 'tools' && nameOf(op);
        if (dotted || indexed) names.add(dotted || indexed);
      }
      tail.unshift(token);
      if (tail.length > 4) tail.pop();
    }
  } catch { /* An incomplete string or comment is normal while streaming. */ }
  return { identified: names.size, tools: [...names].slice(0, 128) };
}

// Only predict straight-line calls. Loops, aliases, branches, and computed dispatch
// get real counts from Pi instead. Traversal is iterative and never used for execution.
function plan(source) {
  const pending = [parse(source, options)], calls = [];
  while (pending.length) {
    const node = pending.pop();
    if (!node?.type) continue;
    if (/Function|Class|^(If|Switch|For|While|DoWhile|Try|Return|Throw|With|Chain|Conditional|Logical)/.test(node.type)) return;
    if (node.type === 'Identifier' && node.name === 'tools') return;
    const fn = node.callee;
    if (node.type === 'CallExpression' && fn.type === 'MemberExpression' &&
        fn.object.type === 'Identifier' && fn.object.name === 'tools') {
      const prop = fn.property;
      const name = fn.computed ? (prop.type === 'Literal' && nameOf(prop)) : prop.name;
      if (!name || calls.length >= 128) return;
      calls.push({ name, at: node.end });
      pending.push(...node.arguments);
      continue;
    }
    for (const child of Object.values(node)) {
      if (Array.isArray(child)) pending.push(...child);
      else if (child?.type) pending.push(child);
    }
  }
  return calls.sort((a, b) => a.at - b.at).map(c => c.name);
}

export function codePreview(code, writing) {
  const source = typeof code === 'string' ? code : '';
  if (source.length > limit) return { writing };
  if (writing) return { writing, ...writingTools(source) };
  try { return { writing, planned: plan(source) }; }
  catch { return { writing }; }
}

export function previewEvent(event) {
  if (event.type === 'tool_execution_start' && isCode(event.toolName)) {
    return { ...event, codePreview: codePreview(event.args?.code, false) };
  }
  const delta = event.assistantMessageEvent;
  if (event.type === 'message_update' && delta?.type?.startsWith('toolcall_')) {
    const index = delta.contentIndex, part = event.message?.content?.[index];
    if (part?.type !== 'toolCall' || !isCode(part.name)) return event;
    const content = event.message.content.slice();
    content[index] = { ...part, codePreview: codePreview(part.arguments?.code, delta.type !== 'toolcall_end') };
    return { ...event, message: { ...event.message, content } };
  }
  return event;
}
