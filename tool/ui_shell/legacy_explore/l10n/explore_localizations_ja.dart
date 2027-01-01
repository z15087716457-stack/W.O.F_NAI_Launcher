// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'explore_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class ExploreLocalizationsJa extends ExploreLocalizations {
  ExploreLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get styleExplore_discardChangesConfirm => '続行して破棄';

  @override
  String get styleExplore_runBusy => '生成中です。しばらくしてからお試しください';

  @override
  String styleExplore_adoptBlockSaved(String name) {
    return 'ブロック「$name」として保存しました';
  }

  @override
  String get styleExplore_adoptBlockEmpty => '保存できる絵師の組み合わせや正のプロンプトがありません';

  @override
  String get styleExplore_appliedToEditor => '編集欄に適用しました';

  @override
  String get explore_back => '画風探索';

  @override
  String get explore_close => '閉じる';

  @override
  String get explore_cancel => 'キャンセル';

  @override
  String get explore_done => '完了';

  @override
  String get explore_more => 'その他';

  @override
  String get explore_rename => '名前を変更';

  @override
  String get explore_remove => '外す';

  @override
  String get explore_copy => 'コピー';

  @override
  String get explore_undo => '元に戻す';

  @override
  String get explore_expand => '展開';

  @override
  String get explore_expandAll => 'すべて表示';

  @override
  String get explore_collapse => '折りたたむ';

  @override
  String get explore_previous => '前へ';

  @override
  String get explore_next => '次へ';

  @override
  String explore_today(Object time) {
    return '今日 $time';
  }

  @override
  String explore_yesterday(Object time) {
    return '昨日 $time';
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
  String get explore_sectionToday => '今日';

  @override
  String get explore_thisWeek => '今週';

  @override
  String get explore_earlier => 'それ以前';

  @override
  String get explore_variables => 'ランダム変数';

  @override
  String get explore_variablesHint => '1 枚ごとに抽選';

  @override
  String get explore_variablesInfo =>
      '有効な順番・ランダムブロックを、それぞれの抽選ルールで使います。「遺伝対象」の抽選結果を結合し、親のプロンプトとして遺伝に使います。';

  @override
  String get explore_variablesEmpty =>
      'プロンプトにランダムブロックがありません。ブロックライブラリから（絵師プールなど）を挿入すると、毎回抽選されます。';

  @override
  String get explore_openBlockLibrary => 'ブロックライブラリを開く';

  @override
  String get explore_variableMissing => 'ブロック削除済み';

  @override
  String explore_poolSize(Object count) {
    return 'プール $count 件';
  }

  @override
  String get explore_evolutionTarget => '遺伝対象';

  @override
  String get explore_draw => '候補を 1 枚引く';

  @override
  String get explore_stopGenerating => '生成を停止';

  @override
  String get explore_busy => '生成中';

  @override
  String get explore_insufficient => 'Anlas が足りません';

  @override
  String explore_count(Object count) {
    return '$count 枚';
  }

  @override
  String explore_favoritesCount(Object count) {
    return 'お気に入り $count';
  }

  @override
  String explore_linesCount(Object count) {
    return '進化ライン $count';
  }

  @override
  String explore_progressChildren(
    Object line,
    Object gen,
    Object done,
    Object total,
  ) {
    return '$line 第 $gen 世代 · $done / $total';
  }

  @override
  String explore_paused(Object where) {
    return '一時停止 · $where';
  }

  @override
  String get explore_sizeSmall => '小さいカード';

  @override
  String get explore_sizeLarge => '大きいカード';

  @override
  String get explore_inspector => 'インスペクター';

  @override
  String get explore_hideInspector => '閉じる';

  @override
  String get explore_tabCandidates => '候補';

  @override
  String get explore_tabEvolution => '進化';

  @override
  String get explore_filterAll => 'すべて';

  @override
  String get explore_filterFavorites => 'お気に入り';

  @override
  String get explore_filterUngrouped => '未分類';

  @override
  String get explore_addGroup => 'グループ';

  @override
  String get explore_deleteGroup => 'グループを削除（メンバーは未分類へ）';

  @override
  String get explore_newLine => '新しい進化ライン';

  @override
  String get explore_deleteLine => '進化ラインを削除';

  @override
  String get explore_evoHelp => '使い方';

  @override
  String get explore_evoHelpBody =>
      '1. お気に入りの候補を選んで進化ラインを開始すると、第 1 世代の親になります。\n2. 「発散 / バランス / 収束」で探索と絞り込みを切り替え、左欄の遺伝子クリックで固定・除外できます。\n3. 良い子や親にチェックして次世代を育成（未選択は淘汰）。過去世代もいつでも展開して追加生成や現在／次世代への引き上げができます。';

  @override
  String get explore_select => '複数選択';

  @override
  String get explore_selectAll => 'すべて選択';

  @override
  String get explore_selectDone => '完了';

  @override
  String get explore_selectExit => '選択を終了  Esc';

  @override
  String get explore_selectHint => 'カードをクリックで選択';

  @override
  String explore_selectedN(Object count) {
    return '$count 枚選択中';
  }

  @override
  String get explore_sortNewest => '新しい順（クリックで古い順に変更）';

  @override
  String get explore_sortOldest => '古い順（クリックで新しい順に変更）';

  @override
  String explore_generatingShort(Object done, Object total) {
    return '生成中 $done / $total';
  }

  @override
  String get explore_filterEmpty => 'このフィルターに一致する候補はありません';

  @override
  String get explore_showAll => 'すべて表示';

  @override
  String explore_queued(Object number) {
    return '待機 #$number';
  }

  @override
  String explore_generatingN(Object number) {
    return '生成中 #$number';
  }

  @override
  String get explore_failed => '生成失敗';

  @override
  String get explore_failedHover => 'ホバーで理由を表示';

  @override
  String get explore_noArtists => '絵師なし';

  @override
  String get explore_parentTip => '進化ラインの親です';

  @override
  String get explore_favorite => 'お気に入り';

  @override
  String get explore_favorited => 'お気に入り済み';

  @override
  String get explore_unfavorite => 'お気に入り解除';

  @override
  String get explore_addToEvolution => '進化に追加';

  @override
  String get explore_startEvolution => '進化を開始';

  @override
  String get explore_saveBlock => 'ブロックとして保存';

  @override
  String get explore_applyToEditor => 'エディターに適用';

  @override
  String get explore_copyArtists => '絵師列をコピー';

  @override
  String get explore_openLarge => '大きく表示';

  @override
  String get explore_group => 'グループ';

  @override
  String get explore_groups => 'グループ';

  @override
  String get explore_groupsHint => '1–9 キーで分類';

  @override
  String get explore_ungroup => 'グループから外す';

  @override
  String get explore_delete => '削除';

  @override
  String explore_deleteN(Object count) {
    return '$count 枚を削除';
  }

  @override
  String get explore_deleteThis => 'この画像を削除';

  @override
  String explore_deleted(Object count) {
    return '$count 枚を削除しました';
  }

  @override
  String get explore_inspectorEmpty => '候補をクリックすると、抽選された絵師がここに表示されます';

  @override
  String explore_childN(Object number) {
    return '子 #$number';
  }

  @override
  String explore_genOp(Object gen, Object op) {
    return '第 $gen 世代 · $op';
  }

  @override
  String get explore_drawn => 'この画像の抽選結果';

  @override
  String get explore_drawEmpty => '今回は空き枠が出ました';

  @override
  String get explore_origin => '生まれ方';

  @override
  String get explore_seed => 'シード';

  @override
  String get explore_elapsed => '所要時間';

  @override
  String get explore_params => 'パラメーター';

  @override
  String get explore_sampler => 'サンプラー';

  @override
  String get explore_model => 'モデル';

  @override
  String explore_steps(Object count) {
    return '$count ステップ';
  }

  @override
  String get explore_fullPrompt => '完全なプロンプト';

  @override
  String get explore_negative => 'ネガティブ';

  @override
  String get explore_failReason => '失敗の理由';

  @override
  String get explore_retryFailed => '失敗した候補を再試行';

  @override
  String get explore_waitHint => '生成されると抽選された絵師がここに表示されます';

  @override
  String explore_mergedArtists(Object count) {
    return 'まとめた絵師 · $count';
  }

  @override
  String get explore_multiHint =>
      'ブロック保存ではこれらの絵師を 1 つにまとめます。進化では 1 枚ずつが親になります。';

  @override
  String get explore_evoEmptyTitle => '進化ラインはまだありません';

  @override
  String get explore_evoEmptyBody =>
      '気に入った候補を選んで「進化を開始」を押すと、良い絵師の組み合わせから新しい組み合わせを育てます。';

  @override
  String get explore_evoGoPick => '候補から選ぶ';

  @override
  String explore_gen(Object number) {
    return '第 $number 世代';
  }

  @override
  String get explore_current => '現在';

  @override
  String explore_genFirst(Object picked, Object children) {
    return '候補から $picked 枚を起点に · 子 $children 枚';
  }

  @override
  String explore_genFrom(
    Object parents,
    Object children,
    Object from,
    Object picked,
  ) {
    return '親 $parents → 子 $children · 第 $from 世代から $picked 枚';
  }

  @override
  String explore_generateChildren(Object count) {
    return '子を $count 枚生成';
  }

  @override
  String explore_children(Object count) {
    return '子 · $count';
  }

  @override
  String explore_pickedN(Object count) {
    return '$count 枚選択';
  }

  @override
  String get explore_breedHint => '残す子（または左の親）をチェック。それ以外は淘汰されます';

  @override
  String explore_breed(Object count, Object next) {
    return '選んだ $count 枚で第 $next 世代を育てる';
  }

  @override
  String get explore_noChildren => 'まだ子がありません · モードを選んで「生成」をクリック';

  @override
  String get explore_opMutation => '変異';

  @override
  String get explore_opCrossover => '交叉';

  @override
  String get explore_opInjection => '注入';

  @override
  String get explore_searchRuns => '探索を検索';

  @override
  String get explore_newRun => '新しい探索';

  @override
  String get explore_newRunHint => '現在のプロンプトと設定で開始。名前は後で変更できます';

  @override
  String explore_runRunning(Object done, Object total) {
    return '生成中 $done/$total';
  }

  @override
  String explore_runPaused(Object done, Object total) {
    return '一時停止 $done/$total';
  }

  @override
  String explore_runFailed(Object count) {
    return '$count 枚失敗';
  }

  @override
  String get explore_noRunMatch => '一致する探索はありません';

  @override
  String get explore_runMenuHint => '自動命名：ランダムブロック名 + 日付 · 行の「⋯」で名前変更・削除';

  @override
  String get explore_deleteRun => '探索を削除';

  @override
  String explore_deleteRunTitle(Object name) {
    return '「$name」を削除しますか？';
  }

  @override
  String explore_deleteRunBody(Object count) {
    return '候補 $count 枚とすべての進化ラインが削除され、元に戻せません。ギャラリーの画像には影響しません。';
  }

  @override
  String explore_deleteLineTitle(Object name) {
    return '進化ライン「$name」を削除しますか？';
  }

  @override
  String explore_deleteLineBody(Object count) {
    return 'このラインの子 $count 枚も削除され、元に戻せません。候補には影響しません。';
  }

  @override
  String get explore_onboardingTitle => 'ランダムブロックで画風を試す';

  @override
  String get explore_onboardingBody => '1 枚ごとに絵師プールから抽選。気に入った組み合わせを残して進化させます。';

  @override
  String get explore_step1 => 'ランダムブロックを入れる';

  @override
  String get explore_step1Body => 'ライブラリのランダムブロック（絵師プールなど）をプロンプトに挿入します。';

  @override
  String get explore_step2 => '候補を引く';

  @override
  String get explore_step2Body => '「候補を 1 枚引く」を押すと、新しい画像が先頭に追加されます。';

  @override
  String get explore_step3 => 'お気に入り・進化・保存';

  @override
  String get explore_step3Body => '気に入ったものを保存して進化させ、満足した組み合わせをブロックにします。';

  @override
  String explore_detected(Object count) {
    return '$count 個検出';
  }

  @override
  String get explore_noVariables => 'ランダムブロックがありません';

  @override
  String get explore_openPrevious => '以前の探索を開く';

  @override
  String explore_evoTitle(Object count) {
    return '$count 枚の候補で進化を開始';
  }

  @override
  String explore_evoJoinTitle(Object count, Object line, Object gen) {
    return '$count 枚を「$line」第 $gen 世代に追加';
  }

  @override
  String get explore_evoStep1 => '親';

  @override
  String get explore_evoStep1Body => '各候補の絵師列が 1 つの親になります';

  @override
  String get explore_evoStep2 => '子';

  @override
  String get explore_evoStep2Body => '交叉・変異・新しい絵師の注入';

  @override
  String get explore_evoStep3 => '選ぶ';

  @override
  String get explore_evoStep3Body => '気に入った子で次の世代へ';

  @override
  String get explore_evoNewLine => '新しい進化ライン';

  @override
  String explore_evoJoin(Object line, Object gen) {
    return '「$line」第 $gen 世代に追加';
  }

  @override
  String get explore_lineName => '進化ライン名';

  @override
  String explore_lineDefault(Object number) {
    return '進化ライン $number';
  }

  @override
  String explore_evoParents(Object count) {
    return '第 1 世代の親 · $count';
  }

  @override
  String explore_evoAddParents(Object count) {
    return '追加する親 · $count';
  }

  @override
  String get explore_addCustom => 'カスタム絵師列を追加';

  @override
  String get explore_customHint =>
      '例：0.8::artist:ciloranko::, artist:rella（Enter で追加）';

  @override
  String get explore_targetBefore => '遺伝対象：';

  @override
  String get explore_targetAfter => 'の抽選結果を結合して親のプロンプトにします';

  @override
  String get explore_noTarget => '遺伝対象がありません。順番またはランダムブロックで遺伝を有効にしてください。';

  @override
  String get explore_createOnly => '作成のみ';

  @override
  String get explore_joinOnly => '追加のみ';

  @override
  String explore_createGenerate(Object count) {
    return '作成して $count 枚生成';
  }

  @override
  String get explore_saveBlockTitle => 'プロンプトブロックとして保存';

  @override
  String get explore_untitled => '無題';

  @override
  String explore_blockFromOne(Object number) {
    return '候補 #$number から';
  }

  @override
  String explore_blockFromMany(Object count) {
    return '$count 枚の候補から（重複なし）';
  }

  @override
  String explore_blockNameMany(Object run, Object count) {
    return '$run · 厳選 $count';
  }

  @override
  String get explore_blockContent => '内容';

  @override
  String get explore_blockArtists => '抽選された絵師のみ';

  @override
  String get explore_blockFull => 'ポジティブ全体';

  @override
  String get explore_blockFullSingle => '候補が 1 枚のときだけ使えます';

  @override
  String get explore_blockRemoveHint => '× で不要な絵師を外す';

  @override
  String explore_blockKept(Object kept, Object total) {
    return '$kept / $total を保持';
  }

  @override
  String get explore_blockName => '名前';

  @override
  String get explore_blockColor => '色';

  @override
  String get explore_blockFolder => '保存先';

  @override
  String get explore_blockRoot => 'ブロックライブラリ（ルート）';

  @override
  String get explore_blockFooter => '保存後、ブロックライブラリからプロンプトにドラッグできます';

  @override
  String get explore_keySpace => 'Space';

  @override
  String explore_parentsCount(Object count) {
    return 'この世代の親 · $count';
  }

  @override
  String explore_genRetained(Object count) {
    return '前世代の親 $count 件を保持';
  }

  @override
  String explore_generateFirstChildren(Object count) {
    return '$count 枚の子を生成';
  }

  @override
  String get explore_modeExplore => '発散';

  @override
  String get explore_modeExploreTip => '高い交叉・入れ替え注入と大きめの重み変化で方向性を広く探ります';

  @override
  String get explore_modeBalanced => '均衡';

  @override
  String get explore_modeBalancedTip => '作家数を安定させたまま交叉・重み調整・少量の入れ替えを行います';

  @override
  String get explore_modeRefine => '収束';

  @override
  String get explore_modeRefineTip => '新規注入・削除を行わず、現在の構成のまま重みだけを細かく詰めます';

  @override
  String get explore_undoGeneration => 'この世代を取消';

  @override
  String get explore_undoGenerationTip => '未生成の空世代を削除して前の世代に戻ります';

  @override
  String get explore_retainParentTip => 'チェックすると選択した子と一緒に次世代へ残します';

  @override
  String get explore_addParentInline => 'カスタム親を追加';

  @override
  String get explore_genesTitle => 'この世代の遺伝子';

  @override
  String get explore_genesHint => 'クリックで固定 / 除外';

  @override
  String explore_geneNormalTip(Object count, Object total) {
    return '親 $count/$total 件に出現 · クリックで必須固定';
  }

  @override
  String get explore_genePinnedTip => '固定中：次の子で必ず保持（削除・置換されません）· クリックで除外へ';

  @override
  String get explore_geneExcludedTip => '除外中：子から外しプールからも引きません · クリックで解除';

  @override
  String get explore_pickNextGen => '次世代に選ぶ';

  @override
  String get explore_pickedNextGen => '次世代に選択済み';

  @override
  String get explore_enableTarget => '遺伝ターゲットを有効化';

  @override
  String get explore_disableTarget => '遺伝ターゲットを無効化';

  @override
  String explore_enableTargetQuick(Object name) {
    return '「$name」の遺伝を有効化';
  }

  @override
  String get explore_removedAtoms => '除外';

  @override
  String get promptBlockLibrary_title => 'プロンプトブロック';

  @override
  String explore_supplementChildren(int count) {
    return 'あと $count 枚追加';
  }

  @override
  String explore_promoteToCurrent(int gen) {
    return '第 $gen 世代の親に追加';
  }

  @override
  String explore_pickedWithHistory(int total, int history) {
    return '$total 件選択（過去世代 $history）';
  }

  @override
  String explore_genCrossAdded(int count) {
    return '過去世代から $count 件';
  }

  @override
  String explore_genParentsKids(int parents, int children) {
    return '親 $parents → 子 $children';
  }
}
