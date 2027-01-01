// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'explore_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class ExploreLocalizationsZh extends ExploreLocalizations {
  ExploreLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get styleExplore_discardChangesConfirm => '继续并丢弃';

  @override
  String get styleExplore_runBusy => '生成进行中，稍后再试';

  @override
  String styleExplore_adoptBlockSaved(String name) {
    return '已存为块「$name」';
  }

  @override
  String get styleExplore_adoptBlockEmpty => '所选候选没有可保存的画师串或正向提示词';

  @override
  String get styleExplore_appliedToEditor => '已套用到编辑区';

  @override
  String get explore_back => '画风探索';

  @override
  String get explore_close => '关闭';

  @override
  String get explore_cancel => '取消';

  @override
  String get explore_done => '完成';

  @override
  String get explore_more => '更多';

  @override
  String get explore_rename => '改名';

  @override
  String get explore_remove => '去掉';

  @override
  String get explore_copy => '复制';

  @override
  String get explore_undo => '撤销';

  @override
  String get explore_expand => '展开';

  @override
  String get explore_expandAll => '展开全部';

  @override
  String get explore_collapse => '收起';

  @override
  String get explore_previous => '上一张';

  @override
  String get explore_next => '下一张';

  @override
  String explore_today(Object time) {
    return '今天 $time';
  }

  @override
  String explore_yesterday(Object time) {
    return '昨天 $time';
  }

  @override
  String explore_monthDay(Object month, Object day, Object time) {
    return '$month月$day日 $time';
  }

  @override
  String explore_fullDate(Object year, Object month, Object day) {
    return '$year年$month月$day日';
  }

  @override
  String get explore_sectionToday => '今天';

  @override
  String get explore_thisWeek => '本周';

  @override
  String get explore_earlier => '更早';

  @override
  String get explore_variables => '随机变量';

  @override
  String get explore_variablesHint => '每张重新抽取';

  @override
  String get explore_variablesInfo =>
      '提示词中启用的顺序或随机块，按各自的抽取规则取值。标“遗传目标”的块会合并抽取结果，组成父本串参与遗传。';

  @override
  String get explore_variablesEmpty => '提示词里还没有随机块。插入块库里的随机块（比如画师池），每张图都会重新抽。';

  @override
  String get explore_openBlockLibrary => '打开块库';

  @override
  String get explore_variableMissing => '块已删除';

  @override
  String explore_poolSize(Object count) {
    return '池 $count 项';
  }

  @override
  String get explore_evolutionTarget => '遗传目标';

  @override
  String get explore_draw => '抽 1 张候选';

  @override
  String get explore_stopGenerating => '停止生成';

  @override
  String get explore_busy => '生成中';

  @override
  String get explore_insufficient => 'Anlas 不够';

  @override
  String explore_count(Object count) {
    return '$count 张';
  }

  @override
  String explore_favoritesCount(Object count) {
    return '收藏 $count';
  }

  @override
  String explore_linesCount(Object count) {
    return '$count 条进化线';
  }

  @override
  String explore_progressChildren(
    Object line,
    Object gen,
    Object done,
    Object total,
  ) {
    return '$line 第 $gen 代 · $done / $total';
  }

  @override
  String explore_paused(Object where) {
    return '已暂停 · $where';
  }

  @override
  String get explore_sizeSmall => '小卡片';

  @override
  String get explore_sizeLarge => '大卡片';

  @override
  String get explore_inspector => '检查器';

  @override
  String get explore_hideInspector => '收起';

  @override
  String get explore_tabCandidates => '候选';

  @override
  String get explore_tabEvolution => '进化';

  @override
  String get explore_filterAll => '全部';

  @override
  String get explore_filterFavorites => '收藏';

  @override
  String get explore_filterUngrouped => '未分组';

  @override
  String get explore_addGroup => '分组';

  @override
  String get explore_deleteGroup => '删除分组（成员回到未分组）';

  @override
  String get explore_newLine => '新进化线';

  @override
  String get explore_deleteLine => '删除进化线';

  @override
  String get explore_evoHelp => '怎么用';

  @override
  String get explore_evoHelpBody =>
      '1. 挑几张喜欢的候选开一条进化线，它们就是第 1 代父本。\n2. 选「发散 / 均衡 / 收口」控制探索或定型；左栏点基因可锁定必保或排除搭便车画师。\n3. 勾选喜欢的子代或老父本培育下一代，未选的自然淘汰；随时可展开任意历史代补抽子代，或跨代选回当前代／下一代。';

  @override
  String get explore_select => '多选';

  @override
  String get explore_selectAll => '全选';

  @override
  String get explore_selectDone => '完成';

  @override
  String get explore_selectExit => '退出多选  Esc';

  @override
  String get explore_selectHint => '点卡片勾选';

  @override
  String explore_selectedN(Object count) {
    return '已选 $count 张';
  }

  @override
  String get explore_sortNewest => '最新候选在前，点击改为最早在前';

  @override
  String get explore_sortOldest => '最早候选在前，点击改为最新在前';

  @override
  String explore_generatingShort(Object done, Object total) {
    return '生成中 $done / $total';
  }

  @override
  String get explore_filterEmpty => '这个筛选下还没有候选';

  @override
  String get explore_showAll => '显示全部';

  @override
  String explore_queued(Object number) {
    return '排队 #$number';
  }

  @override
  String explore_generatingN(Object number) {
    return '生成中 #$number';
  }

  @override
  String get explore_failed => '生成失败';

  @override
  String get explore_failedHover => '悬停查看原因';

  @override
  String get explore_noArtists => '没有抽到画师';

  @override
  String get explore_parentTip => '已经是进化线的父本';

  @override
  String get explore_favorite => '收藏';

  @override
  String get explore_favorited => '已收藏';

  @override
  String get explore_unfavorite => '取消收藏';

  @override
  String get explore_addToEvolution => '加入进化';

  @override
  String get explore_startEvolution => '开始进化';

  @override
  String get explore_saveBlock => '存为块';

  @override
  String get explore_applyToEditor => '套用到编辑区';

  @override
  String get explore_copyArtists => '复制画师串';

  @override
  String get explore_openLarge => '看大图';

  @override
  String get explore_group => '分组';

  @override
  String get explore_groups => '分组';

  @override
  String get explore_groupsHint => '按 1–9 快速归组';

  @override
  String get explore_ungroup => '移出分组';

  @override
  String get explore_delete => '删除';

  @override
  String explore_deleteN(Object count) {
    return '删除 $count 张';
  }

  @override
  String get explore_deleteThis => '删除这张';

  @override
  String explore_deleted(Object count) {
    return '已删除 $count 张';
  }

  @override
  String get explore_inspectorEmpty => '点一张候选，这里会写出它抽到了哪些画师';

  @override
  String explore_childN(Object number) {
    return '子代 #$number';
  }

  @override
  String explore_genOp(Object gen, Object op) {
    return '第 $gen 代 · $op';
  }

  @override
  String get explore_drawn => '本张抽到';

  @override
  String get explore_drawEmpty => '这次没有抽中（池里有空项）';

  @override
  String get explore_origin => '怎么来的';

  @override
  String get explore_seed => '种子';

  @override
  String get explore_elapsed => '耗时';

  @override
  String get explore_params => '参数';

  @override
  String get explore_sampler => '采样器';

  @override
  String get explore_model => '模型';

  @override
  String explore_steps(Object count) {
    return '$count 步';
  }

  @override
  String get explore_fullPrompt => '完整提示词';

  @override
  String get explore_negative => '负面';

  @override
  String get explore_failReason => '失败原因';

  @override
  String get explore_retryFailed => '重试失败的候选';

  @override
  String get explore_waitHint => '生成好以后这里会显示它抽到的画师';

  @override
  String explore_mergedArtists(Object count) {
    return '合在一起的画师 · $count';
  }

  @override
  String get explore_multiHint => '存为块会把这些画师合成一个块；开始进化时每张都是一个父本。';

  @override
  String get explore_evoEmptyTitle => '还没有进化线';

  @override
  String get explore_evoEmptyBody => '在候选里挑几张喜欢的，点“开始进化”，让好的画师组合继续杂交出新组合。';

  @override
  String get explore_evoGoPick => '去候选里挑';

  @override
  String explore_gen(Object number) {
    return '第 $number 代';
  }

  @override
  String get explore_current => '当前';

  @override
  String explore_genFirst(Object picked, Object children) {
    return '从候选里选了 $picked 张作为起点 · $children 张子代';
  }

  @override
  String explore_genFrom(
    Object parents,
    Object children,
    Object from,
    Object picked,
  ) {
    return '$parents 个父本 → $children 张子代 · 由第 $from 代挑 $picked 张';
  }

  @override
  String explore_generateChildren(Object count) {
    return '再生成 $count 张子代';
  }

  @override
  String explore_children(Object count) {
    return '子代 · $count';
  }

  @override
  String explore_pickedN(Object count) {
    return '已选 $count';
  }

  @override
  String get explore_breedHint => '勾选留下的子代（或左侧老父本），其余自然淘汰';

  @override
  String explore_breed(Object count, Object next) {
    return '用选中的 $count 张培育第 $next 代';
  }

  @override
  String get explore_noChildren => '还没有子代 · 选好进化节奏后点“生成”';

  @override
  String get explore_opMutation => '变异';

  @override
  String get explore_opCrossover => '交叉';

  @override
  String get explore_opInjection => '注入';

  @override
  String get explore_searchRuns => '搜索探索';

  @override
  String get explore_newRun => '新建探索';

  @override
  String get explore_newRunHint => '用当前提示词和参数开一个新的，名字可以之后改';

  @override
  String explore_runRunning(Object done, Object total) {
    return '生成中 $done/$total';
  }

  @override
  String explore_runPaused(Object done, Object total) {
    return '已暂停 $done/$total';
  }

  @override
  String explore_runFailed(Object count) {
    return '$count 张失败';
  }

  @override
  String get explore_noRunMatch => '没有匹配的探索';

  @override
  String get explore_runMenuHint => '自动命名：随机块名 + 日期 · 悬停一行点“⋯”改名或删除';

  @override
  String get explore_deleteRun => '删除探索';

  @override
  String explore_deleteRunTitle(Object name) {
    return '删除“$name”？';
  }

  @override
  String explore_deleteRunBody(Object count) {
    return '$count 张候选和所有进化线会一起删掉，不能撤销。图库里的图不受影响。';
  }

  @override
  String explore_deleteLineTitle(Object name) {
    return '删除进化线“$name”？';
  }

  @override
  String explore_deleteLineBody(Object count) {
    return '它生成的 $count 张子代会一起删掉，不能撤销。候选不受影响。';
  }

  @override
  String get explore_onboardingTitle => '用随机块试画风';

  @override
  String get explore_onboardingBody => '每张图从画师池里重新抽，挑出喜欢的组合，再让它们进化。';

  @override
  String get explore_step1 => '放一个随机块';

  @override
  String get explore_step1Body => '在提示词里插入块库里的随机块，比如画师池。';

  @override
  String get explore_step2 => '抽取候选图';

  @override
  String get explore_step2Body => '点击“抽 1 张候选”，新图会排在候选列表最前面。';

  @override
  String get explore_step3 => '收藏、进化、存为块';

  @override
  String get explore_step3Body => '喜欢的收藏起来，拿去进化，满意的组合存成块。';

  @override
  String explore_detected(Object count) {
    return '已检测到 $count 个';
  }

  @override
  String get explore_noVariables => '还没有随机块';

  @override
  String get explore_openPrevious => '打开以前的探索';

  @override
  String explore_evoTitle(Object count) {
    return '用 $count 张候选开始进化';
  }

  @override
  String explore_evoJoinTitle(Object count, Object line, Object gen) {
    return '把 $count 张加入“$line”第 $gen 代';
  }

  @override
  String get explore_evoStep1 => '父本';

  @override
  String get explore_evoStep1Body => '每张候选的画师串是一个父本';

  @override
  String get explore_evoStep2 => '子代';

  @override
  String get explore_evoStep2Body => '交叉、变异、注入新画师';

  @override
  String get explore_evoStep3 => '挑选';

  @override
  String get explore_evoStep3Body => '勾选喜欢的，培育下一代';

  @override
  String get explore_evoNewLine => '新建进化线';

  @override
  String explore_evoJoin(Object line, Object gen) {
    return '加入“$line”第 $gen 代';
  }

  @override
  String get explore_lineName => '进化线名称';

  @override
  String explore_lineDefault(Object number) {
    return '进化线 $number';
  }

  @override
  String explore_evoParents(Object count) {
    return '第 1 代父本 · $count';
  }

  @override
  String explore_evoAddParents(Object count) {
    return '加入的父本 · $count';
  }

  @override
  String get explore_addCustom => '再加一段自定义画师串';

  @override
  String get explore_customHint =>
      '比如 0.8::artist:ciloranko::, artist:rella（回车添加）';

  @override
  String get explore_targetBefore => '遗传目标：';

  @override
  String get explore_targetAfter => '合并抽取结果，组成父本串';

  @override
  String get explore_noTarget => '还没有遗传目标。请在顺序或随机块上开启遗传。';

  @override
  String get explore_createOnly => '只创建';

  @override
  String get explore_joinOnly => '只加入';

  @override
  String explore_createGenerate(Object count) {
    return '创建并生成 $count 张';
  }

  @override
  String get explore_saveBlockTitle => '存为提示词块';

  @override
  String get explore_untitled => '未命名';

  @override
  String explore_blockFromOne(Object number) {
    return '来自候选 #$number';
  }

  @override
  String explore_blockFromMany(Object count) {
    return '来自 $count 张候选，已合并去重';
  }

  @override
  String explore_blockNameMany(Object run, Object count) {
    return '$run · 精选 $count';
  }

  @override
  String get explore_blockContent => '内容';

  @override
  String get explore_blockArtists => '只要抽到的画师';

  @override
  String get explore_blockFull => '完整正向提示词';

  @override
  String get explore_blockFullSingle => '只有一张候选时可以存完整提示词';

  @override
  String get explore_blockRemoveHint => '点 × 去掉不要的画师';

  @override
  String explore_blockKept(Object kept, Object total) {
    return '保留 $kept / $total';
  }

  @override
  String get explore_blockName => '名称';

  @override
  String get explore_blockColor => '颜色';

  @override
  String get explore_blockFolder => '放到块库';

  @override
  String get explore_blockRoot => '块库（根目录）';

  @override
  String get explore_blockFooter => '存好后可以在块库里拖进提示词';

  @override
  String get explore_keySpace => '空格';

  @override
  String explore_parentsCount(Object count) {
    return '本代父本 · $count';
  }

  @override
  String explore_genRetained(Object count) {
    return '保留 $count 个上代父本';
  }

  @override
  String explore_generateFirstChildren(Object count) {
    return '生成 $count 张子代';
  }

  @override
  String get explore_modeExplore => '发散';

  @override
  String get explore_modeExploreTip => '高交叉与较多换血注入、较大幅度权重扰动，适合前期寻找方向';

  @override
  String get explore_modeBalanced => '均衡';

  @override
  String get explore_modeBalancedTip => '画师数量保持稳定，交叉、权重微调与少量换血均衡推进';

  @override
  String get explore_modeRefine => '收口';

  @override
  String get explore_modeRefineTip => '0 注入、0 删画师，锁定现有画师组合，仅做精细权重微调';

  @override
  String get explore_undoGeneration => '撤销本代';

  @override
  String get explore_undoGenerationTip => '删除这个尚未生图的空世代，退回上一代重新挑选';

  @override
  String get explore_retainParentTip => '勾选可随选中子代一起保留到下一代';

  @override
  String get explore_addParentInline => '加自定义父本';

  @override
  String get explore_genesTitle => '本代基因';

  @override
  String get explore_genesHint => '点击锁定 / 排除';

  @override
  String explore_geneNormalTip(Object count, Object total) {
    return '本代出现 $count/$total 次 · 点击锁定为必保基因';
  }

  @override
  String get explore_genePinnedTip => '已锁定：下批子代必保留，不被删除或换血 · 点击改为排除';

  @override
  String get explore_geneExcludedTip => '已排除：下批子代剥离且不再注入 · 点击恢复';

  @override
  String get explore_pickNextGen => '选入下一代';

  @override
  String get explore_pickedNextGen => '已选入下一代';

  @override
  String get explore_enableTarget => '开启遗传目标';

  @override
  String get explore_disableTarget => '关闭遗传目标';

  @override
  String explore_enableTargetQuick(Object name) {
    return '开启「$name」遗传';
  }

  @override
  String get explore_removedAtoms => '已移除';

  @override
  String get promptBlockLibrary_title => '提示词块';

  @override
  String explore_supplementChildren(int count) {
    return '补抽 $count 张';
  }

  @override
  String explore_promoteToCurrent(int gen) {
    return '加入第 $gen 代父本';
  }

  @override
  String explore_pickedWithHistory(int total, int history) {
    return '已选 $total（含历史代 $history）';
  }

  @override
  String explore_genCrossAdded(int count) {
    return '跨代引入 $count 个';
  }

  @override
  String explore_genParentsKids(int parents, int children) {
    return '$parents 个父本 → $children 张子代';
  }
}

/// The translations for Chinese, as used in Taiwan (`zh_TW`).
class ExploreLocalizationsZhTw extends ExploreLocalizationsZh {
  ExploreLocalizationsZhTw() : super('zh_TW');

  @override
  String get styleExplore_discardChangesConfirm => '繼續並丟棄';

  @override
  String get styleExplore_runBusy => '生成進行中，稍後再試';

  @override
  String styleExplore_adoptBlockSaved(String name) {
    return '已存為塊「$name」';
  }

  @override
  String get styleExplore_adoptBlockEmpty => '所選候選沒有可儲存的畫師串或正向提示詞';

  @override
  String get styleExplore_appliedToEditor => '已套用到編輯區';

  @override
  String get explore_back => '畫風探索';

  @override
  String get explore_close => '關閉';

  @override
  String get explore_cancel => '取消';

  @override
  String get explore_done => '完成';

  @override
  String get explore_more => '更多';

  @override
  String get explore_rename => '改名';

  @override
  String get explore_remove => '去掉';

  @override
  String get explore_copy => '複製';

  @override
  String get explore_undo => '復原';

  @override
  String get explore_expand => '展開';

  @override
  String get explore_expandAll => '展開全部';

  @override
  String get explore_collapse => '收起';

  @override
  String get explore_previous => '上一張';

  @override
  String get explore_next => '下一張';

  @override
  String explore_today(Object time) {
    return '今天 $time';
  }

  @override
  String explore_yesterday(Object time) {
    return '昨天 $time';
  }

  @override
  String explore_monthDay(Object month, Object day, Object time) {
    return '$month月$day日 $time';
  }

  @override
  String explore_fullDate(Object year, Object month, Object day) {
    return '$year年$month月$day日';
  }

  @override
  String get explore_sectionToday => '今天';

  @override
  String get explore_thisWeek => '本週';

  @override
  String get explore_earlier => '更早';

  @override
  String get explore_variables => '隨機變數';

  @override
  String get explore_variablesHint => '每張重新抽取';

  @override
  String get explore_variablesInfo =>
      '提示詞中啟用的順序或隨機塊，按各自的抽取規則取值。標“遺傳目標”的塊會合並抽取結果，組成父本串參與遺傳。';

  @override
  String get explore_variablesEmpty => '提示詞裡還沒有隨機塊。插入塊庫裡的隨機塊（比如畫師池），每張圖都會重新抽。';

  @override
  String get explore_openBlockLibrary => '開啟塊庫';

  @override
  String get explore_variableMissing => '塊已刪除';

  @override
  String explore_poolSize(Object count) {
    return '池 $count 項';
  }

  @override
  String get explore_evolutionTarget => '遺傳目標';

  @override
  String get explore_draw => '抽 1 張候選';

  @override
  String get explore_stopGenerating => '停止生成';

  @override
  String get explore_busy => '生成中';

  @override
  String get explore_insufficient => 'Anlas 不夠';

  @override
  String explore_count(Object count) {
    return '$count 張';
  }

  @override
  String explore_favoritesCount(Object count) {
    return '收藏 $count';
  }

  @override
  String explore_linesCount(Object count) {
    return '$count 條進化線';
  }

  @override
  String explore_progressChildren(
    Object line,
    Object gen,
    Object done,
    Object total,
  ) {
    return '$line 第 $gen 代 · $done / $total';
  }

  @override
  String explore_paused(Object where) {
    return '已暫停 · $where';
  }

  @override
  String get explore_sizeSmall => '小卡片';

  @override
  String get explore_sizeLarge => '大卡片';

  @override
  String get explore_inspector => '檢查器';

  @override
  String get explore_hideInspector => '收起';

  @override
  String get explore_tabCandidates => '候選';

  @override
  String get explore_tabEvolution => '進化';

  @override
  String get explore_filterAll => '全部';

  @override
  String get explore_filterFavorites => '收藏';

  @override
  String get explore_filterUngrouped => '未分組';

  @override
  String get explore_addGroup => '分組';

  @override
  String get explore_deleteGroup => '刪除分組（成員回到未分組）';

  @override
  String get explore_newLine => '新進化線';

  @override
  String get explore_deleteLine => '刪除進化線';

  @override
  String get explore_evoHelp => '怎麼用';

  @override
  String get explore_evoHelpBody =>
      '1. 挑幾張喜歡的候選開一條進化線，它們就是第 1 代父本。\n2. 選「發散 / 均衡 / 收口」控制探索或定型；左欄點基因可鎖定必保或排除搭便車畫師。\n3. 勾選喜歡的子代或老父本培育下一代，未選的自然淘汰；隨時可展開任意歷史代補抽子代，或跨代選回當前代／下一代。';

  @override
  String get explore_select => '多選';

  @override
  String get explore_selectAll => '全選';

  @override
  String get explore_selectDone => '完成';

  @override
  String get explore_selectExit => '退出多選  Esc';

  @override
  String get explore_selectHint => '點卡片勾選';

  @override
  String explore_selectedN(Object count) {
    return '已選 $count 張';
  }

  @override
  String get explore_sortNewest => '最新候選在前，點選改為最早在前';

  @override
  String get explore_sortOldest => '最早候選在前，點選改為最新在前';

  @override
  String explore_generatingShort(Object done, Object total) {
    return '生成中 $done / $total';
  }

  @override
  String get explore_filterEmpty => '這個篩選下還沒有候選';

  @override
  String get explore_showAll => '顯示全部';

  @override
  String explore_queued(Object number) {
    return '排隊 #$number';
  }

  @override
  String explore_generatingN(Object number) {
    return '生成中 #$number';
  }

  @override
  String get explore_failed => '生成失敗';

  @override
  String get explore_failedHover => '懸停檢視原因';

  @override
  String get explore_noArtists => '沒有抽到畫師';

  @override
  String get explore_parentTip => '已經是進化線的父本';

  @override
  String get explore_favorite => '收藏';

  @override
  String get explore_favorited => '已收藏';

  @override
  String get explore_unfavorite => '取消收藏';

  @override
  String get explore_addToEvolution => '加入進化';

  @override
  String get explore_startEvolution => '開始進化';

  @override
  String get explore_saveBlock => '存為塊';

  @override
  String get explore_applyToEditor => '套用到編輯區';

  @override
  String get explore_copyArtists => '複製畫師串';

  @override
  String get explore_openLarge => '看大圖';

  @override
  String get explore_group => '分組';

  @override
  String get explore_groups => '分組';

  @override
  String get explore_groupsHint => '按 1–9 快速歸組';

  @override
  String get explore_ungroup => '移出分組';

  @override
  String get explore_delete => '刪除';

  @override
  String explore_deleteN(Object count) {
    return '刪除 $count 張';
  }

  @override
  String get explore_deleteThis => '刪除這張';

  @override
  String explore_deleted(Object count) {
    return '已刪除 $count 張';
  }

  @override
  String get explore_inspectorEmpty => '點一張候選，這裡會寫出它抽到了哪些畫師';

  @override
  String explore_childN(Object number) {
    return '子代 #$number';
  }

  @override
  String explore_genOp(Object gen, Object op) {
    return '第 $gen 代 · $op';
  }

  @override
  String get explore_drawn => '本張抽到';

  @override
  String get explore_drawEmpty => '這次沒有抽中（池裡有空項）';

  @override
  String get explore_origin => '怎麼來的';

  @override
  String get explore_seed => '種子';

  @override
  String get explore_elapsed => '耗時';

  @override
  String get explore_params => '參數';

  @override
  String get explore_sampler => '取樣器';

  @override
  String get explore_model => '模型';

  @override
  String explore_steps(Object count) {
    return '$count 步';
  }

  @override
  String get explore_fullPrompt => '完整提示詞';

  @override
  String get explore_negative => '負面';

  @override
  String get explore_failReason => '失敗原因';

  @override
  String get explore_retryFailed => '重試失敗的候選';

  @override
  String get explore_waitHint => '生成好以後這裡會顯示它抽到的畫師';

  @override
  String explore_mergedArtists(Object count) {
    return '合在一起的畫師 · $count';
  }

  @override
  String get explore_multiHint => '存為塊會把這些畫師合成一個塊；開始進化時每張都是一個父本。';

  @override
  String get explore_evoEmptyTitle => '還沒有進化線';

  @override
  String get explore_evoEmptyBody => '在候選裡挑幾張喜歡的，點“開始進化”，讓好的畫師組合繼續雜交出新組合。';

  @override
  String get explore_evoGoPick => '去候選裡挑';

  @override
  String explore_gen(Object number) {
    return '第 $number 代';
  }

  @override
  String get explore_current => '當前';

  @override
  String explore_genFirst(Object picked, Object children) {
    return '從候選裡選了 $picked 張作為起點 · $children 張子代';
  }

  @override
  String explore_genFrom(
    Object parents,
    Object children,
    Object from,
    Object picked,
  ) {
    return '$parents 個父本 → $children 張子代 · 由第 $from 代挑 $picked 張';
  }

  @override
  String explore_generateChildren(Object count) {
    return '再生成 $count 張子代';
  }

  @override
  String explore_children(Object count) {
    return '子代 · $count';
  }

  @override
  String explore_pickedN(Object count) {
    return '已選 $count';
  }

  @override
  String get explore_breedHint => '勾選留下的子代（或左側老父本），其餘自然淘汰';

  @override
  String explore_breed(Object count, Object next) {
    return '用選中的 $count 張培育第 $next 代';
  }

  @override
  String get explore_noChildren => '還沒有子代 · 選好進化節奏後點“生成”';

  @override
  String get explore_opMutation => '變異';

  @override
  String get explore_opCrossover => '交叉';

  @override
  String get explore_opInjection => '注入';

  @override
  String get explore_searchRuns => '搜尋探索';

  @override
  String get explore_newRun => '新增探索';

  @override
  String get explore_newRunHint => '用當前提示詞和參數開一個新的，名字可以之後改';

  @override
  String explore_runRunning(Object done, Object total) {
    return '生成中 $done/$total';
  }

  @override
  String explore_runPaused(Object done, Object total) {
    return '已暫停 $done/$total';
  }

  @override
  String explore_runFailed(Object count) {
    return '$count 張失敗';
  }

  @override
  String get explore_noRunMatch => '沒有匹配的探索';

  @override
  String get explore_runMenuHint => '自動命名：隨機塊名 + 日期 · 懸停一行點“⋯”改名或刪除';

  @override
  String get explore_deleteRun => '刪除探索';

  @override
  String explore_deleteRunTitle(Object name) {
    return '刪除“$name”？';
  }

  @override
  String explore_deleteRunBody(Object count) {
    return '$count 張候選和所有進化線會一起刪掉，不能復原。圖庫裡的圖不受影響。';
  }

  @override
  String explore_deleteLineTitle(Object name) {
    return '刪除進化線“$name”？';
  }

  @override
  String explore_deleteLineBody(Object count) {
    return '它生成的 $count 張子代會一起刪掉，不能復原。候選不受影響。';
  }

  @override
  String get explore_onboardingTitle => '用隨機塊試畫風';

  @override
  String get explore_onboardingBody => '每張圖從畫師池裡重新抽，挑出喜歡的組合，再讓它們進化。';

  @override
  String get explore_step1 => '放一個隨機塊';

  @override
  String get explore_step1Body => '在提示詞裡插入塊庫裡的隨機塊，比如畫師池。';

  @override
  String get explore_step2 => '抽取候選圖';

  @override
  String get explore_step2Body => '點選“抽 1 張候選”，新圖會排在候選列表最前面。';

  @override
  String get explore_step3 => '收藏、進化、存為塊';

  @override
  String get explore_step3Body => '喜歡的收藏起來，拿去進化，滿意的組合存成塊。';

  @override
  String explore_detected(Object count) {
    return '已檢測到 $count 個';
  }

  @override
  String get explore_noVariables => '還沒有隨機塊';

  @override
  String get explore_openPrevious => '開啟以前的探索';

  @override
  String explore_evoTitle(Object count) {
    return '用 $count 張候選開始進化';
  }

  @override
  String explore_evoJoinTitle(Object count, Object line, Object gen) {
    return '把 $count 張加入“$line”第 $gen 代';
  }

  @override
  String get explore_evoStep1 => '父本';

  @override
  String get explore_evoStep1Body => '每張候選的畫師串是一個父本';

  @override
  String get explore_evoStep2 => '子代';

  @override
  String get explore_evoStep2Body => '交叉、變異、注入新畫師';

  @override
  String get explore_evoStep3 => '挑選';

  @override
  String get explore_evoStep3Body => '勾選喜歡的，培育下一代';

  @override
  String get explore_evoNewLine => '新增進化線';

  @override
  String explore_evoJoin(Object line, Object gen) {
    return '加入“$line”第 $gen 代';
  }

  @override
  String get explore_lineName => '進化線名稱';

  @override
  String explore_lineDefault(Object number) {
    return '進化線 $number';
  }

  @override
  String explore_evoParents(Object count) {
    return '第 1 代父本 · $count';
  }

  @override
  String explore_evoAddParents(Object count) {
    return '加入的父本 · $count';
  }

  @override
  String get explore_addCustom => '再加一段自訂畫師串';

  @override
  String get explore_customHint =>
      '比如 0.8::artist:ciloranko::, artist:rella（回車新增）';

  @override
  String get explore_targetBefore => '遺傳目標：';

  @override
  String get explore_targetAfter => '合併抽取結果，組成父本串';

  @override
  String get explore_noTarget => '還沒有遺傳目標。請在順序或隨機塊上開啟遺傳。';

  @override
  String get explore_createOnly => '只建立';

  @override
  String get explore_joinOnly => '只加入';

  @override
  String explore_createGenerate(Object count) {
    return '建立並生成 $count 張';
  }

  @override
  String get explore_saveBlockTitle => '存為提示詞塊';

  @override
  String get explore_untitled => '未命名';

  @override
  String explore_blockFromOne(Object number) {
    return '來自候選 #$number';
  }

  @override
  String explore_blockFromMany(Object count) {
    return '來自 $count 張候選，已合併去重';
  }

  @override
  String explore_blockNameMany(Object run, Object count) {
    return '$run · 精選 $count';
  }

  @override
  String get explore_blockContent => '內容';

  @override
  String get explore_blockArtists => '只要抽到的畫師';

  @override
  String get explore_blockFull => '完整正向提示詞';

  @override
  String get explore_blockFullSingle => '只有一張候選時可以存完整提示詞';

  @override
  String get explore_blockRemoveHint => '點 × 去掉不要的畫師';

  @override
  String explore_blockKept(Object kept, Object total) {
    return '保留 $kept / $total';
  }

  @override
  String get explore_blockName => '名稱';

  @override
  String get explore_blockColor => '顏色';

  @override
  String get explore_blockFolder => '放到塊庫';

  @override
  String get explore_blockRoot => '塊庫（根目錄）';

  @override
  String get explore_blockFooter => '存好後可以在塊庫裡拖進提示詞';

  @override
  String get explore_keySpace => '空格';

  @override
  String explore_parentsCount(Object count) {
    return '本代父本 · $count';
  }

  @override
  String explore_genRetained(Object count) {
    return '保留 $count 個上代父本';
  }

  @override
  String explore_generateFirstChildren(Object count) {
    return '生成 $count 張子代';
  }

  @override
  String get explore_modeExplore => '發散';

  @override
  String get explore_modeExploreTip => '高交叉與較多換血注入、較大幅度權重擾動，適合前期尋找方向';

  @override
  String get explore_modeBalanced => '均衡';

  @override
  String get explore_modeBalancedTip => '畫師數量保持穩定，交叉、權重微調與少量換血均衡推進';

  @override
  String get explore_modeRefine => '收口';

  @override
  String get explore_modeRefineTip => '0 注入、0 刪畫師，鎖定現有畫師組合，僅做精細權重微調';

  @override
  String get explore_undoGeneration => '復原本代';

  @override
  String get explore_undoGenerationTip => '刪除這個尚未生圖的空世代，退回上一代重新挑選';

  @override
  String get explore_retainParentTip => '勾選可隨選中子代一起保留到下一代';

  @override
  String get explore_addParentInline => '加自訂父本';

  @override
  String get explore_genesTitle => '本代基因';

  @override
  String get explore_genesHint => '點選鎖定 / 排除';

  @override
  String explore_geneNormalTip(Object count, Object total) {
    return '本代出現 $count/$total 次 · 點選鎖定為必保基因';
  }

  @override
  String get explore_genePinnedTip => '已鎖定：下批子代必保留，不被刪除或換血 · 點選改為排除';

  @override
  String get explore_geneExcludedTip => '已排除：下批子代剝離且不再注入 · 點選恢復';

  @override
  String get explore_pickNextGen => '選入下一代';

  @override
  String get explore_pickedNextGen => '已選入下一代';

  @override
  String get explore_enableTarget => '開啟遺傳目標';

  @override
  String get explore_disableTarget => '關閉遺傳目標';

  @override
  String explore_enableTargetQuick(Object name) {
    return '開啟「$name」遺傳';
  }

  @override
  String get explore_removedAtoms => '已移除';

  @override
  String get promptBlockLibrary_title => '提示詞塊';

  @override
  String explore_supplementChildren(int count) {
    return '補抽 $count 張';
  }

  @override
  String explore_promoteToCurrent(int gen) {
    return '加入第 $gen 代父本';
  }

  @override
  String explore_pickedWithHistory(int total, int history) {
    return '已選 $total（含歷史代 $history）';
  }

  @override
  String explore_genCrossAdded(int count) {
    return '跨代引入 $count 個';
  }

  @override
  String explore_genParentsKids(int parents, int children) {
    return '$parents 個父本 → $children 張子代';
  }
}
