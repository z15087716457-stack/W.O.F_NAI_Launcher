/// Text Studio Agent 专用工具清单（与生图 Agent 工具完全隔离）。
const naiTextAgentDomainToolNames = [
  'persona_manage',
  'lorebook_manage',
  'lorebook_group_manage',
  'scenario_manage',
  'story_setup_update',
  'story_blocks_manage',
  'preset_manage',
  'board_agent',
  'story_board',
];

const naiTextAgentToolNames = [
  'text_context',
  ...naiTextAgentDomainToolNames,
  'ask_user',
  'read',
  'write',
  'edit',
  'bash',
];

const naiTextAgentDefaultToolNames = [
  'read',
  'write',
  'edit',
  'bash',
  'text_context',
  'ask_user',
  'codemode',
];
