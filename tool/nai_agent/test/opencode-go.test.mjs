import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createStudioSession } from '../lib/session.mjs';

const apiKey = 'synthetic-opencode-go-key';

function sseStream(lines) {
  return new Response(lines.join(''), {
    headers: { 'content-type': 'text/event-stream' },
  });
}

test('OpenCode Go native Pi provider routes Anthropic, OpenAI Responses, and OpenAI Completions with x-opencode-session', async t => {
  const root = await mkdtemp(join(tmpdir(), 'studio-opencode-go-'));
  const seen = [];
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    const headers = new Headers(options.headers);
    const body = JSON.parse(options.body);
    const parsed = new URL(String(url));
    const pathname = parsed.pathname;
    seen.push({
      url: parsed.origin + pathname,
      session: headers.get('x-opencode-session'),
      authorization: headers.get('authorization'),
      apiKey: headers.get('x-api-key'),
      body,
    });
    if (pathname.endsWith('/messages')) {
      const emit = (type, fields) => `event: ${type}\ndata: ${JSON.stringify({ type, ...fields })}\n\n`;
      return sseStream([
        emit('message_start', { message: { id: 'msg_1', type: 'message', role: 'assistant', model: body.model, content: [], usage: { input_tokens: 10, output_tokens: 0 } } }),
        emit('content_block_start', { index: 0, content_block: { type: 'text', text: '' } }),
        emit('content_block_delta', { index: 0, delta: { type: 'text_delta', text: 'ok-anthropic' } }),
        emit('content_block_stop', { index: 0 }),
        emit('message_delta', { delta: { stop_reason: 'end_turn' }, usage: { output_tokens: 4 } }),
        emit('message_stop', {}),
      ]);
    }
    if (pathname.endsWith('/responses')) {
      const emit = (type, fields) => `event: ${type}\ndata: ${JSON.stringify({ type, ...fields })}\n\n`;
      const item = { type: 'message', id: 'msg_2', role: 'assistant', status: 'completed',
        content: [{ type: 'output_text', text: 'ok-responses', annotations: [] }] };
      return sseStream([
        emit('response.created', { response: { id: 'resp_1', status: 'in_progress', output: [] } }),
        emit('response.output_item.added', { output_index: 0, item: { ...item, content: [] } }),
        emit('response.content_part.added', { item_id: item.id, output_index: 0, content_index: 0, part: { type: 'output_text', text: '', annotations: [] } }),
        emit('response.output_text.delta', { item_id: item.id, output_index: 0, content_index: 0, delta: 'ok-responses' }),
        emit('response.output_item.done', { output_index: 0, item }),
        emit('response.completed', { response: { id: 'resp_1', status: 'completed', output: [item], usage: { input_tokens: 10, output_tokens: 4, total_tokens: 14 } } }),
      ]);
    }
    const chunk = (delta, finish_reason = null) =>
      `data: ${JSON.stringify({ id: 'chat_1', object: 'chat.completion.chunk', model: body.model, choices: [{ index: 0, delta, finish_reason }] })}\n\n`;
    return sseStream([
      chunk({ role: 'assistant' }),
      chunk({ content: 'ok-chat' }),
      chunk({}, 'stop'),
      `data: ${JSON.stringify({ choices: [], usage: { prompt_tokens: 10, completion_tokens: 4, total_tokens: 14 } })}\n\n`,
      'data: [DONE]\n\n',
    ]);
  });

  const cases = [
    {
      modelId: 'claude-haiku-5-5',
      protocol: 'anthropicMessages',
      expectedUrl: 'https://opencode.ai/inference/go/anthropic/v1/messages',
      expectedText: 'ok-anthropic',
      checkAuth: req => assert.equal(req.apiKey, apiKey),
    },
    {
      modelId: 'gpt-6-luna',
      protocol: 'openaiResponses',
      expectedUrl: 'https://opencode.ai/inference/go/openai/v1/responses',
      expectedText: 'ok-responses',
      checkAuth: req => assert.equal(req.authorization, 'Bearer ' + apiKey),
    },
    {
      modelId: 'deepseek-v4-pro',
      protocol: 'openaiChatCompletions',
      expectedUrl: 'https://opencode.ai/inference/go/openai/v1/chat/completions',
      expectedText: 'ok-chat',
      checkAuth: req => assert.equal(req.authorization, 'Bearer ' + apiKey),
    },
    {
      // Unlisted future model still falls back cleanly and preserves x-opencode-session.
      modelId: 'future-go-model',
      protocol: 'openaiChatCompletions',
      expectedUrl: 'https://opencode.ai/inference/go/openai/v1/chat/completions',
      expectedText: 'ok-chat',
      checkAuth: req => assert.equal(req.authorization, 'Bearer ' + apiKey),
    },
  ];

  try {
    for (const [i, item] of cases.entries()) {
      const created = await createStudioSession({
        cwd: join(root, 'workspace-' + i),
        agentDir: join(root, 'agent-' + i),
        systemPrompt: 'Synthetic OpenCode Go test.',
        config: {
          providerId: 'opencode_go',
          nativeProvider: 'opencode-go',
          modelId: item.modelId,
          protocol: item.protocol,
          baseUrl: 'https://opencode.ai/inference/go/openai/v1',
          apiKey,
          vision: true,
          tools: true,
          reasoning: true,
          thinkingLevel: 'max',
          nextSuggestion: false,
          cacheWarming: 'off',
        },
        executeTool: async () => ({ content: [{ type: 'text', text: '{}' }] }),
      });
      try {
        await created.session.prompt('Say ok.');
        const reply = created.session.messages.at(-1);
        assert.equal(reply.stopReason, 'stop', JSON.stringify(reply));
        assert.equal(reply.content[0].text, item.expectedText);
        const req = seen.at(-1);
        assert.equal(req.url, item.expectedUrl);
        assert.ok(req.session && req.session.length > 0, 'x-opencode-session must be sent');
        item.checkAuth(req);
      } finally {
        await created.close();
      }
    }
  } finally {
    await rm(root, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 });
  }
});
