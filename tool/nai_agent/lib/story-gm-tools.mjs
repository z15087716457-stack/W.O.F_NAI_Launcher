import { Type } from 'typebox';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

const kvEntrySchema = Type.Object({
  key: Type.String({ minLength: 1, maxLength: 60 }),
  value: Type.String({ maxLength: 400 }),
}, { additionalProperties: false });

const checklistItemSchema = Type.Object({
  text: Type.String({ minLength: 1, maxLength: 240 }),
  done: Type.Optional(Type.Boolean()),
}, { additionalProperties: false });

const meterItemSchema = Type.Object({
  label: Type.String({ minLength: 1, maxLength: 60 }),
  value: Type.Number(),
  max: Type.Number({ exclusiveMinimum: 0 }),
  unit: Type.Optional(Type.String({ maxLength: 24 })),
  tone: Type.Optional(E(['accent', 'ok', 'warn', 'err', 'muted'])),
  note: Type.Optional(Type.String({ maxLength: 120 })),
}, { additionalProperties: false });

const anyObjectSchema = Type.Record(Type.String(), Type.Any());

/// 供右侧常规文本 Agent 使用的完整 `story_board` 协同工具（支持卡片增删改、排序与委托组件维护代理绘制微场景）。
export const storyBoardToolDefinition = {
  name: 'story_board',
  description: [
    'Manage the active story\'s Dynamic Story Board cards (starts blank; zero fixed templates).',
    '- Lightweight native cards (`set_card`): text, tags, kv, list, meters (progress bars), or compact svg (include `summary`). Optional `position` ("top"|"bottom") or `after_id` controls placement.',
    '- Reorder cards (`reorder`): pass ordered `card_ids` array (unlisted cards follow in existing order).',
    '- Rich interactive HTML/Canvas micro-scenes: delegate via `build_scene` or `edit_scene`, or hot-update live state via `patch_state`.',
  ].join(' '),
  parameters: Type.Object({
    action: E(['list', 'get', 'set_card', 'patch_state', 'build_scene', 'edit_scene', 'reorder', 'remove_card']),
    story_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    title: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    kind: Type.Optional(E(['text', 'tags', 'kv', 'list', 'meters', 'svg', 'scene'])),
    content: Type.Optional(Type.String({ maxLength: 4000 })),
    tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
    entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
    items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
    meters: Type.Optional(Type.Array(meterItemSchema, { maxItems: 16 })),
    svg: Type.Optional(Type.String({ maxLength: 32768 })),
    summary: Type.Optional(Type.String({ maxLength: 600 })),
    state: Type.Optional(anyObjectSchema),
    initial_state: Type.Optional(anyObjectSchema),
    brief: Type.Optional(Type.String({ maxLength: 4000 })),
    instruction: Type.Optional(Type.String({ maxLength: 4000 })),
    position: Type.Optional(E(['top', 'bottom'])),
    after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    card_ids: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    title_border: Type.Optional(Type.Boolean()),
    title_fill: Type.Optional(Type.Boolean()),
    pinned: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

/// 主代理（Story GM）与故事专属组件子代理（Board & Forge Subagent）的极简唯一沟通口：
/// 主代理不写任何卡片 schema、排序数组、SVG 或 HTML，直接把剧情变化与界面需求交给组件子代理并接收精炼回执。
export const boardAgentBridgeToolDefinition = {
  name: 'board_agent',
  description: [
    'Communicate with this story\'s dedicated Board & Scene Craft subagent that owns the entire Dynamic Story Board (status/kv, meters, checklists, tags, notes, SVG props, interactive micro-scenes, and card ordering).',
    'Pass concrete story updates, stat/inventory/location changes, layout priorities, or visual component requests in clear natural language.',
    'The subagent persists its own memory for this story, executes all board updates/drawing/sorting, and returns a concise summary plus current board state.',
  ].join(' '),
  parameters: Type.Object({
    message: Type.String({ minLength: 1, maxLength: 6000 }),
  }, { additionalProperties: false }),
};

export const lorebookManageToolDefinition = {
  name: 'lorebook_manage',
  description: 'Manage Lorebook entries in the active story (list/get also inspect attached World & Setting Packs and enabled General Asset Pool entries; upsert/delete write exclusively to the current story). Supports free-form custom category names fitting the story genre (empty string = uncategorized), optional evocative icon key (e.g. person, torii, city, castle, wave, clock, key, sword, parchment, compass, lantern, cat, anomaly, skull, dossier, shield, book, planet, chip), trigger_mode (keyword/constant/manual), secondary_keys/selective_logic, regex, priority, sticky/cooldown/delay, and recursion flags. Use sparingly when introducing persistent canon worth recalling in future chapters.',
  parameters: Type.Object({
    action: E(['list', 'get', 'upsert', 'delete']),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    query: Type.Optional(Type.String({ maxLength: 160 })),
    name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
    content: Type.Optional(Type.String({ maxLength: 6000 })),
    enabled: Type.Optional(Type.Boolean()),
    category: Type.Optional(Type.String({ maxLength: 40 })),
    icon: Type.Optional(Type.Union([Type.String({ maxLength: 40 }), Type.Null()])),
    trigger_mode: Type.Optional(E(['keyword', 'constant', 'manual'])),
    secondary_keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
    selective_logic: Type.Optional(E(['andAny', 'notAll', 'notAny', 'andAll'])),
    case_sensitive: Type.Optional(Type.Boolean()),
    match_whole_words: Type.Optional(Type.Boolean()),
    use_regex: Type.Optional(Type.Boolean()),
    priority: Type.Optional(Type.Integer({ minimum: -999, maximum: 9999 })),
    sticky: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
    cooldown: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
    delay: Type.Optional(Type.Integer({ minimum: 0, maximum: 999 })),
    exclude_recursion: Type.Optional(Type.Boolean()),
    prevent_recursion: Type.Optional(Type.Boolean()),
    delay_until_recursion: Type.Optional(Type.Boolean()),
    highlight_in_prose: Type.Optional(Type.Union([Type.Boolean(), Type.Null()])),
  }, { additionalProperties: false }),
};

export const scheduleEventToolDefinition = {
  name: 'schedule_event',
  description: [
    'Schedule, update, list, or cancel proactive world events in the active foreground story (only when dramatically warranted—never spam on calm turns).',
    '- kind="event": hidden delayed surprise (no countdown shown to the player; triggers once delay elapses while player is not actively typing). Use for sudden noises, incoming texts/calls, delayed NPC replies, or unfolding hazards.',
    '- kind="deadline": visible floating countdown strip above the composer (automatically cancelled if the player replies in time; triggers timeout consequence when it hits 0).',
    '- Optional presentation fields match the genre: `icon` (any key from the 204-icon pixel library or synonym alias), `tone` (accent/warn/danger/mystic/emerald/muted or #RRGGBB), `fx` (sweep/pulse/tremor/glitch/beacon/none border animation), `tag` (2-12 char eyebrow badge shown on the triggered prose), and optional trigger sound `sfx` (with `sfx_filter` and stereo `sfx_pan`).',
  ].join(' '),
  parameters: Type.Object({
    action: E(['set', 'cancel', 'list']),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
    delay_seconds: Type.Optional(Type.Integer({ minimum: 10, maximum: 600 })),
    kind: Type.Optional(E(['event', 'deadline'])),
    label: Type.Optional(Type.String({ maxLength: 80 })),
    tag: Type.Optional(Type.String({ maxLength: 12 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    fx: Type.Optional(E(['sweep', 'pulse', 'tremor', 'glitch', 'beacon', 'none'])),
    sfx: Type.Optional(Type.String({ maxLength: 64 })),
    sfx_filter: Type.Optional(E(['none', 'muffled', 'radio', 'echo'])),
    sfx_pan: Type.Optional(Type.Number({ minimum: -1, maximum: 1 })),
    cancel_on_user_input: Type.Optional(Type.Boolean()),
    prompt: Type.Optional(Type.String({ maxLength: 1000 })),
  }, { additionalProperties: false }),
};

const diceModifierSchema = Type.Object({
  label: Type.String({ minLength: 1, maxLength: 48 }),
  value: Type.Integer(),
}, { additionalProperties: false });

export const rollCheckToolDefinition = {
  name: 'roll_check',
  description: [
    'Execute a true-RNG dice check (backed by cryptographic Random.secure()) with unrestricted dice/DC rules.',
    '- mode="interactive": pauses after your dramatic setup prose and mounts a centered pending check card above the composer for the player to roll. Once rolled, the true result is automatically sent back to you in `<roll_result>` so you narrate the outcome. Choose `style` to match the scene: `plaque` (default tabletop card), `horizon` (probability ruler for high-stakes/extreme odds), `crest` (octagonal seal for lockpicking/wards/mechanisms), `ticket` (tear-off slip for checkpoints/contracts/lots), `tumbler` (mechanical reel for gambling/safes/hacking), `wheel` (radial fate dial for roulette/rituals), `lot` (Eastern bamboo divination tally).',
    '- mode="auto": resolves immediately mid-turn and returns the real roll result to you so you weave it directly into this reply. `hidden=false` (default) displays a compact expandable result tag above your prose; `hidden=true` keeps it GM-secret.',
    '- `expr` supports arbitrary NdM, advantage/disadvantage (`2d20kh1`/`2d20kl1`), dice pools (`5d6>=5`), inline constants (`2d6+1`), and O(1) theatrical extremes (`99999999d1`, `10000d6`). Keep normal gameplay DCs fair and reserve extremes for intentional dramatic beats.',
  ].join(' '),
  parameters: Type.Object({
    mode: E(['interactive', 'auto']),
    style: Type.Optional(E(['plaque', 'horizon', 'crest', 'ticket', 'tumbler', 'wheel', 'lot'])),
    expr: Type.String({ minLength: 1, maxLength: 64 }),
    modifiers: Type.Optional(Type.Array(diceModifierSchema, { maxItems: 12 })),
    compare: Type.Optional(E(['gte', 'gt', 'lte', 'lt', 'tiered', 'pool', 'raw'])),
    dc: Type.Optional(Type.Integer()),
    partial_dc: Type.Optional(Type.Integer()),
    coc_tiers: Type.Optional(Type.Boolean()),
    crit_success: Type.Optional(Type.Integer()),
    crit_fail: Type.Optional(Type.Integer()),
    label: Type.String({ minLength: 1, maxLength: 96 }),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    hidden: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const deckItemSchema = Type.Object({
  id: Type.String({ minLength: 1, maxLength: 64 }),
  name: Type.String({ minLength: 1, maxLength: 64 }),
  hint: Type.Optional(Type.String({ maxLength: 160 })),
  icon: Type.Optional(Type.String({ maxLength: 40 })),
  tone: Type.Optional(Type.String({ maxLength: 24 })),
  meta: Type.Optional(Type.String({ maxLength: 24 })),
  verb: Type.Optional(Type.String({ maxLength: 20 })),
  enabled: Type.Optional(Type.Boolean()),
  discardable: Type.Optional(Type.Boolean()),
}, { additionalProperties: false });

export const deckManageToolDefinition = {
  name: 'deck_manage',
  description: [
    'Manage this story\'s custom on-demand Player Action Deck (a bottom-bar interactive menu hidden until populated; can be a survival backpack, business ledger/shop, cyber terminal, spellbook, or surreal palette of colors/memories/concepts).',
    '- `configure`: set entry `title`, `icon`, `tone`, and popover `size` (sm/md/lg/xl or custom `width`/`max_height`/`columns`).',
    '- `upsert_tab` / `replace_tab_items` / `remove_tab`: manage 1 or more tabs (single tab automatically hides the tab bar; multi-tab displays mouse-wheel scrollable tabs). Set optional `capacity` for backpacks/storage; adding beyond `capacity` puts the tab into red soft-overload (`over_capacity: true`) so the player can compare and discard items.',
    '- `upsert_item` / `remove_item` / `get`: add/update/remove items (`meta` holds any price/count/cooldown text; `verb` holds optional action prefix like 购买/划燃/执行).',
  ].join(' '),
  parameters: Type.Object({
    action: E(['get', 'configure', 'upsert_tab', 'replace_tab_items', 'remove_tab', 'upsert_item', 'remove_item']),
    title: Type.Optional(Type.String({ maxLength: 48 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    size: Type.Optional(E(['sm', 'md', 'lg', 'xl'])),
    width: Type.Optional(Type.Union([Type.Number({ minimum: 300, maximum: 640 }), Type.Null()])),
    max_height: Type.Optional(Type.Union([Type.Number({ minimum: 220, maximum: 520 }), Type.Null()])),
    columns: Type.Optional(Type.Union([E([1, 2]), Type.Null()])),
    tab_id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
    tab_title: Type.Optional(Type.String({ minLength: 1, maxLength: 48 })),
    tab_icon: Type.Optional(Type.String({ maxLength: 40 })),
    tab_tone: Type.Optional(Type.String({ maxLength: 24 })),
    capacity: Type.Optional(Type.Union([Type.Integer({ minimum: 1, maximum: 999 }), Type.Null()])),
    item: Type.Optional(deckItemSchema),
    items: Type.Optional(Type.Array(deckItemSchema, { maxItems: 64 })),
    item_id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
  }, { additionalProperties: false }),
};

const stageChoiceSchema = Type.Object({
  mode: Type.Optional(E(['do', 'say'])),
  label: Type.String({ minLength: 1, maxLength: 36 }),
  text: Type.String({ minLength: 1, maxLength: 200 }),
  icon: Type.Optional(Type.String({ maxLength: 40 })),
  tone: Type.Optional(Type.String({ maxLength: 24 })),
  shape: Type.Optional(E(['clean', 'chamfer', 'seal', 'jagged'])),
  fx: Type.Optional(E(['none', 'blood', 'ember', 'glint', 'tremor', 'glitch', 'pulse'])),
  hint: Type.Optional(Type.String({ maxLength: 96 })),
}, { additionalProperties: false });

const stageAmbLayerSchema = Type.Object({
  id: Type.String({ minLength: 1, maxLength: 64 }),
  vol: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1.0 })),
  fade: Type.Optional(Type.Integer({ minimum: 60, maximum: 6000 })),
  filter: Type.Optional(E(['none', 'muffled', 'radio', 'echo'])),
  pan: Type.Optional(Type.Number({ minimum: -1, maximum: 1 })),
  pitch: Type.Optional(Type.Number({ minimum: 0.75, maximum: 1.3 })),
}, { additionalProperties: false });

const stageBgmSchema = Type.Union([
  Type.String({ minLength: 1, maxLength: 80 }),
  Type.Object({
    id: Type.String({ minLength: 1, maxLength: 80 }),
    vol: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1.0 })),
    fade: Type.Optional(Type.Integer({ minimum: 80, maximum: 6000 })),
    fadeMs: Type.Optional(Type.Integer({ minimum: 80, maximum: 6000 })),
    loop: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
]);

export const storyStageToolDefinition = {
  name: 'story_stage',
  description: [
    'Update the active story\'s book-header subtitle, reading-canvas ambient FX, scene backdrop image, single-track BGM music, persistent ambient sound layers, floating composer outer-rim aura FX, and/or pivotal narrative choices.',
    '- `subtitle`: set or update the short caption under the story title (pass "" to clear).',
    '- `bg_fx`: persistent low-opacity ambient atmosphere behind prose (`none` | `vignette` | `mist` | `embers` | `rain` | `snow` | `static`), tinted by optional `bg_tone` (semantic color or `#RRGGBB`) and `bg_intensity` (`low` | `mid` | `high`). Clear back to `none` (or `clear_bg_fx: true`) when the scene calms down.',
    '- `bg_image` / `bg_transition` / `bg_blur` / `clear_bg_image`: when `[Story Visual Stage Assets]` lists scene backdrops, switch full-bleed scene background image by `bg_image` id (`bg_transition`: `fade` | `black`, optional `bg_blur: true` for inner-monologue focus; `clear_bg_image: true` clears back to clean canvas).',
    '- `bgm` / `clear_bgm`: play or crossfade single-track story music when `[Story Music BGM]` lists tracks (string `custom:<id>` or `{id, vol?, fade?, loop?}`; pass `clear_bgm: true` or `bgm: "off"` to fade out BGM cleanly).',
    '- `amb_layers` / `clear_amb`: stack or adjust persistent ambient sound layers (`id` from built-in ambience library or `custom:<id>`, plus optional `vol`/`fade`/`filter`/`pan`/`pitch`); pass `clear_amb: true` to smoothly fade out existing ambient layers (alone to silence, or combined with `amb_layers` to replace).',
    '- `pulse_fx`: one-shot dramatic canvas cue (`flash` lightning/camera, `quake` brief tremor, `heartbeat` crimson vignette throb) that plays once and does not persist.',
    '- `composer_fx`: restrained outer-rim aura around the fixed floating composer (`none` | `mist` | `embers` | `frost` | `pulse` | `sweep` | `glitch`) with optional `composer_tone`. Clear back to `none` (or `clear_composer_fx: true`) when tension subsides.',
    '- `choices`: optional curated list (up to 4) of pivotal player choices with optional `icon`, `tone`, `shape` (`clean`|`chamfer`|`seal`|`jagged`), `fx` (`none`|`blood`|`ember`|`glint`|`tremor`|`glitch`|`pulse`), and `hint`. Use sparingly—ordinary turns stay clean.',
  ].join(' '),
  parameters: Type.Object({
    subtitle: Type.Optional(Type.String({ maxLength: 160 })),
    bg_fx: Type.Optional(E(['none', 'vignette', 'mist', 'embers', 'rain', 'snow', 'static'])),
    bg_tone: Type.Optional(Type.String({ maxLength: 24 })),
    bg_intensity: Type.Optional(E(['low', 'mid', 'high'])),
    pulse_fx: Type.Optional(E(['flash', 'quake', 'heartbeat'])),
    clear_bg_fx: Type.Optional(Type.Boolean()),
    bg_image: Type.Optional(Type.String({ maxLength: 80 })),
    bg_transition: Type.Optional(E(['fade', 'black'])),
    bg_blur: Type.Optional(Type.Boolean()),
    clear_bg_image: Type.Optional(Type.Boolean()),
    composer_fx: Type.Optional(E(['none', 'mist', 'embers', 'frost', 'pulse', 'sweep', 'glitch'])),
    composer_tone: Type.Optional(Type.String({ maxLength: 24 })),
    clear_composer_fx: Type.Optional(Type.Boolean()),
    bgm: Type.Optional(stageBgmSchema),
    clear_bgm: Type.Optional(Type.Boolean()),
    amb_layers: Type.Optional(Type.Array(stageAmbLayerSchema, { maxItems: 6 })),
    clear_amb: Type.Optional(Type.Boolean()),
    choices: Type.Optional(Type.Array(stageChoiceSchema, { maxItems: 4 })),
  }, { additionalProperties: false }),
};

export const storyGmToolDefinitions = [
  boardAgentBridgeToolDefinition,
  lorebookManageToolDefinition,
  scheduleEventToolDefinition,
  rollCheckToolDefinition,
  deckManageToolDefinition,
  storyStageToolDefinition,
];

/// 故事专属组件子代理（`agentProfile: 'board_agent'`）的独立工具集：全权管理面板卡片、排序、SVG 与离线沙盒微场景。
export const boardAgentToolDefinitions = [
  {
    name: 'board_list',
    description: 'List all Dynamic Story Board cards in their exact current display order (with id, title, kind, summary, state, state_schema, and recent story excerpt).',
    parameters: Type.Object({}, { additionalProperties: false }),
  },
  {
    name: 'board_get_card',
    description: 'Read a single board card\'s full details including raw SVG or HTML scene source before refining it.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_set_card',
    description: 'Create or update a native Dynamic Story Board card (text, tags, kv, list, meters, or sanitized svg with summary). Existing cards update in place unless position/after_id is explicitly provided.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      title: Type.String({ minLength: 1, maxLength: 80 }),
      kind: E(['text', 'tags', 'kv', 'list', 'meters', 'svg']),
      content: Type.Optional(Type.String({ maxLength: 4000 })),
      tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
      entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
      items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
      meters: Type.Optional(Type.Array(meterItemSchema, { maxItems: 16 })),
      svg: Type.Optional(Type.String({ maxLength: 32768 })),
      summary: Type.Optional(Type.String({ maxLength: 600 })),
      position: Type.Optional(E(['top', 'bottom'])),
      after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      icon: Type.Optional(Type.String({ maxLength: 40 })),
      tone: Type.Optional(Type.String({ maxLength: 24 })),
      title_border: Type.Optional(Type.Boolean()),
      title_fill: Type.Optional(Type.Boolean()),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_patch_state',
    description: 'Hot-patch an existing interactive `scene` card\'s live JSON state without reloading HTML.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      state: anyObjectSchema,
      summary: Type.Optional(Type.String({ maxLength: 600 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_commit_scene',
    description: 'Validate and publish a self-contained offline HTML/CSS/SVG/Canvas/JS interactive `scene` card (auto-checks CSP/syntax, saves rollback snapshot, supports dual docked/popout layout & window.storyHost).',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      title: Type.String({ minLength: 1, maxLength: 80 }),
      summary: Type.String({ minLength: 1, maxLength: 600 }),
      html: Type.String({ minLength: 1, maxLength: 98304 }),
      state: Type.Optional(anyObjectSchema),
      state_schema: Type.Optional(Type.Record(Type.String(), Type.String())),
      actions_emitted: Type.Optional(Type.Array(Type.String({ maxLength: 200 }), { maxItems: 24 })),
      position: Type.Optional(E(['top', 'bottom'])),
      after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      icon: Type.Optional(Type.String({ maxLength: 40 })),
      tone: Type.Optional(Type.String({ maxLength: 24 })),
      title_border: Type.Optional(Type.Boolean()),
      title_fill: Type.Optional(Type.Boolean()),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_reorder',
    description: 'Reorder Dynamic Story Board cards by passing their IDs in desired top-to-bottom display order (any unlisted cards remain at the end in existing order). Respect manual user ordering unless layout is cluttered or requested.',
    parameters: Type.Object({
      card_ids: Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_remove_card',
    description: 'Remove an obsolete card from the Dynamic Story Board by ID.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
    }, { additionalProperties: false }),
  },
];

/// 兼容旧名导出（`scene_forge` 现统一映射到故事专属 `board_agent` 工具集）。
export const sceneForgeToolDefinitions = boardAgentToolDefinitions;

export function storyGmTools(execute) {
  return storyGmToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}

export function boardAgentTools(execute) {
  return boardAgentToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}

export const sceneForgeTools = boardAgentTools;
