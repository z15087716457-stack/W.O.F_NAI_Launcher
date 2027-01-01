import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'agent_contract.dart';

/// 侧栏内部共享：数据、操作，以及页面层的几个服务（执行并提示失败、改名弹窗、
/// 放大看图、往输入框插字、轻提示）。由 [AgentPanel] 提供。
class AgentScope extends InheritedModel<String> {
  const AgentScope({
    super.key,
    required super.child,
    required this.data,
    required this.actions,
    required this.slots,
    required this.run,
    required this.rename,
    required this.zoom,
    required this.insert,
    required this.toast,
    required this.confirm,
    required this.undoToast,
  });

  final AgentViewData data;
  final AgentActions actions;
  final AgentSlots slots;

  /// 执行一个返回 bool 的操作；false 或抛错时显示「操作没有完成」。
  final Future<void> Function(Future<bool> Function() action) run;

  /// 改名弹窗。
  final void Function({
    required String title,
    required String value,
    required Future<bool> Function(String value) save,
    bool editBlocks,
  })
  rename;

  /// 放大看图；[group] 给同一组的图时可以左右切换。
  final void Function(AgentImage image, {List<AgentImage>? group}) zoom;

  /// 往输入框光标处插入文字（快捷任务、`@` 引用、`/` 技能、欢迎页任务块）。
  /// [replace] 为 true 时替换整个输入框。
  final void Function(String text, {bool replace}) insert;

  /// 轻提示（「已复制」）。
  final void Function(String text) toast;

  /// 确认弹窗；[optOut] 非 null 时多一个「不再提醒」勾选框。
  /// 返回 null = 取消；否则 `(勾选了不再提醒)`。
  final Future<(bool,)?> Function({
    required String title,
    required String message,
    required String confirm,
    bool danger,
    String? optOut,
  })
  confirm;

  /// 带「撤销」的底部提示（约 6 秒），点撤销调 [onUndo]。
  final void Function(String text, Future<bool> Function() onUndo) undoToast;

  static AgentScope of(BuildContext context) =>
      InheritedModel.inheritFrom<AgentScope>(context)!;

  static AgentScope controlsOf(BuildContext context) =>
      InheritedModel.inheritFrom<AgentScope>(context, aspect: 'controls')!;

  static AgentScope composerOf(BuildContext context) =>
      InheritedModel.inheritFrom<AgentScope>(context, aspect: 'composer')!;

  static AgentScope headerOf(BuildContext context) =>
      InheritedModel.inheritFrom<AgentScope>(context, aspect: 'header')!;

  static bool _sameList<T>(List<T> a, List<T> b, bool Function(T, T) equal) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) && !equal(a[i], b[i])) return false;
    }
    return true;
  }

  bool _sameComposer(AgentScope old) {
    final a = data, b = old.data;
    final ca = a.composer, cb = b.composer;
    if (a.chat.id != b.chat.id ||
        a.workspace.id != b.workspace.id ||
        a.status != b.status ||
        a.permission != b.permission ||
        a.permissionLocked != b.permissionLocked ||
        a.bypassWarned != b.bypassWarned ||
        ca.text != cb.text ||
        ca.canSend != cb.canSend ||
        ca.blocked != cb.blocked ||
        ca.importing != cb.importing ||
        ca.canAttachCanvas != cb.canAttachCanvas ||
        ca.showAttachCanvas != cb.showAttachCanvas ||
        ca.enterSends != cb.enterSends ||
        ca.suggestion != cb.suggestion ||
        (slots.readBlock == null) != (old.slots.readBlock == null) ||
        a.thinking.selected != b.thinking.selected ||
        a.thinking.followsModel != b.thinking.followsModel ||
        (slots.draftMentions != null) != (old.slots.draftMentions != null) ||
        (actions.onSelectSlashCommand != null) !=
            (old.actions.onSelectSlashCommand != null) ||
        (actions.onAcceptSuggestion != null) !=
            (old.actions.onAcceptSuggestion != null)) {
      return false;
    }
    if (!listEquals(a.notices, b.notices)) return false;
    if (!listEquals(a.thinking.options, b.thinking.options)) return false;
    if (!_sameList(
      ca.attachments,
      cb.attachments,
      (x, y) =>
          x.id == y.id &&
          x.name == y.name &&
          x.image == y.image &&
          x.width == y.width &&
          x.height == y.height &&
          x.metadata?.prompt == y.metadata?.prompt &&
          x.metadata?.characters == y.metadata?.characters,
    )) {
      return false;
    }
    if (!_sameList(
      ca.queue,
      cb.queue,
      (x, y) => x.id == y.id && x.text == y.text && x.kind == y.kind,
    )) {
      return false;
    }
    if (!_sameList(
      a.models,
      b.models,
      (x, y) =>
          x.providerId == y.providerId &&
          x.modelId == y.modelId &&
          x.label == y.label &&
          x.provider == y.provider &&
          x.selected == y.selected &&
          x.logoAsset == y.logoAsset &&
          x.mark == y.mark,
    )) {
      return false;
    }
    if (!_sameList(
      a.mentions,
      b.mentions,
      (x, y) =>
          x.id == y.id &&
          x.kind == y.kind &&
          x.label == y.label &&
          x.detail == y.detail &&
          x.image == y.image,
    )) {
      return false;
    }
    if (!_sameList(
      a.skills,
      b.skills,
      (x, y) => x.name == y.name && x.description == y.description,
    )) {
      return false;
    }
    if (!_sameList(
      a.slashCommands,
      b.slashCommands,
      (x, y) =>
          x.kind == y.kind &&
          x.name == y.name &&
          x.description == y.description &&
          x.argumentHint == y.argumentHint &&
          x.source == y.source,
    )) {
      return false;
    }
    return true;
  }

  bool _sameHeader(AgentScope old) {
    final a = data, b = old.data;
    if (a.chat.id != b.chat.id ||
        a.chat.title != b.chat.title ||
        a.chat.externalClient != b.chat.externalClient ||
        a.chat.canExport != b.chat.canExport ||
        a.chat.state != b.chat.state ||
        a.workspace.id != b.workspace.id ||
        a.workspace.name != b.workspace.name ||
        a.status != b.status ||
        (a.memory != null) != (b.memory != null) ||
        a.shelf.count != b.shelf.count ||
        a.usage.tokens != b.usage.tokens ||
        a.usage.window != b.usage.window ||
        slots.showHeaderMark != old.slots.showHeaderMark ||
        slots.headerMark != old.slots.headerMark) {
      return false;
    }
    return _sameList(
      a.chats,
      b.chats,
      (x, y) => x.id == y.id && x.title == y.title && x.state == y.state,
    );
  }

  @override
  bool updateShouldNotify(AgentScope old) =>
      data != old.data || actions != old.actions || slots != old.slots;

  @override
  bool updateShouldNotifyDependent(AgentScope old, Set<String> dependencies) {
    if (dependencies.contains('controls') &&
        (data.status != old.data.status ||
            data.retryProgress != old.data.retryProgress ||
            data.chat.id != old.data.chat.id ||
            data.workspace.id != old.data.workspace.id)) {
      return true;
    }
    if (dependencies.contains('header') && !_sameHeader(old)) {
      return true;
    }
    return dependencies.contains('composer') && !_sameComposer(old);
  }
}
