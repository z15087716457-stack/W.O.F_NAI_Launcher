import 'dart:convert';

/// `scene` 微场景 HTML 静态安全与结构校验结果。
class SceneValidationResult {
  const SceneValidationResult({
    required this.ok,
    this.errors = const [],
    this.sanitizedHtml = '',
  });

  final bool ok;
  final List<String> errors;
  final String sanitizedHtml;
}

/// 动态面板 2.0 的 `svg` 与 `scene` 沙盒静态校验、语义主题色注入与离线 CSP 包装器。
///
/// 纯 Dart 实现，供数据层、工匠子代理服务端校验与 UI/WebView2 渲染层共用。
class SceneHtmlSanitizer {
  static const hostMembers = {
    'getState',
    'onState',
    'setState',
    'sendAction',
    'fillInput',
    'theme',
    'onTheme',
    'isGenerating',
    'onGenerating',
    'isPaused',
    'onPause',
  };
  static const int maxSvgBytes = 32768;
  static const int maxSceneHtmlBytes = 98304;

  static final _scriptBlockRe = RegExp(
    r'<script\b[^>]*>[\s\S]*?</script>',
    caseSensitive: false,
  );
  static final _foreignObjRe = RegExp(
    r'<foreignObject\b[^>]*>[\s\S]*?</foreignObject>',
    caseSensitive: false,
  );
  static final _eventAttrRe = RegExp(
    r'''\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)''',
    caseSensitive: false,
  );
  static final _jsHrefRe = RegExp(
    r'''\b(?:xlink:)?href\s*=\s*(?:"\s*javascript:[^"]*"|'\s*javascript:[^']*')''',
    caseSensitive: false,
  );
  static final _extHrefRe = RegExp(
    r'''\b(?:xlink:)?href\s*=\s*(?:"\s*https?:[^"]*"|'\s*https?:[^']*')''',
    caseSensitive: false,
  );

  /// 清理 `svg` 卡片源码并替换 Studio 语义主题色变量（`var(--ink)`、`var(--accent)` 等）。
  /// 若源码无效或超限，返回 `null`。
  static String? sanitizeBoardSvg(
    String raw, {
    Map<String, String> themeVars = const {},
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (utf8.encode(trimmed).length > maxSvgBytes) return null;

    var cleaned = trimmed
        .replaceAll(_scriptBlockRe, '')
        .replaceAll(_foreignObjRe, '')
        .replaceAll(_eventAttrRe, '')
        .replaceAll(_jsHrefRe, '')
        .replaceAll(_extHrefRe, '');

    final lower = cleaned.toLowerCase();
    final startIdx = lower.indexOf('<svg');
    final endIdx = lower.lastIndexOf('</svg>');
    if (startIdx < 0 || endIdx <= startIdx) return null;
    cleaned = cleaned.substring(startIdx, endIdx + 6);

    for (final entry in themeVars.entries) {
      final token = entry.key; // e.g. '--ink'
      cleaned = cleaned.replaceAll('var($token)', entry.value);
      cleaned = cleaned.replaceAll('var( $token )', entry.value);
    }
    return cleaned;
  }

  static final List<(RegExp, String)> _forbiddenScenePatterns = [
    (
      RegExp(r'''<script\b[^>]*\bsrc\s*=''', caseSensitive: false),
      'External <script src=...> is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(
        r'''<link\b[^>]*\bhref\s*=\s*["']\s*https?://''',
        caseSensitive: false,
      ),
      'External stylesheet links are forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'''<iframe\b''', caseSensitive: false),
      'Nested <iframe> is forbidden in scene sandbox.',
    ),
    (
      RegExp(r'\bfetch\s*\(', caseSensitive: false),
      'Network fetch() is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\bXMLHttpRequest\b', caseSensitive: false),
      'XMLHttpRequest is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\bWebSocket\b', caseSensitive: false),
      'WebSocket is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\bnavigator\s*\.\s*sendBeacon\b', caseSensitive: false),
      'navigator.sendBeacon is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\bwindow\s*\.\s*open\s*\(', caseSensitive: false),
      'window.open() is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\bdocument\s*\.\s*cookie\b', caseSensitive: false),
      'document.cookie is forbidden in offline scene sandbox.',
    ),
    (
      RegExp(r'\b(?:localStorage|sessionStorage)\b'),
      'Use storyHost.setState(...) instead of localStorage/sessionStorage.',
    ),
  ];

  /// 静态校验 `scene` 微场景 HTML 的安全性与基本标签完整性（供工匠子代理自检与客户端兜底）。
  static SceneValidationResult validateSceneHtml(String raw) {
    final trimmed = raw.trim();
    final errors = <String>[];
    if (trimmed.isEmpty) {
      return const SceneValidationResult(
        ok: false,
        errors: ['Scene HTML must not be empty.'],
      );
    }
    final byteLen = utf8.encode(trimmed).length;
    if (byteLen > maxSceneHtmlBytes) {
      errors.add(
        'Scene HTML exceeds ${maxSceneHtmlBytes ~/ 1024}KB limit ($byteLen bytes).',
      );
    }
    for (final (re, msg) in _forbiddenScenePatterns) {
      if (re.hasMatch(trimmed)) {
        errors.add(msg);
      }
    }
    final openScripts = RegExp(
      r'<script\b[^>]*>',
      caseSensitive: false,
    ).allMatches(trimmed).length;
    final closeScripts = RegExp(
      r'</script\s*>',
      caseSensitive: false,
    ).allMatches(trimmed).length;
    if (openScripts != closeScripts) {
      errors.add(
        'Unbalanced <script> tags ($openScripts open vs $closeScripts close).',
      );
    }
    final openStyles = RegExp(
      r'<style\b[^>]*>',
      caseSensitive: false,
    ).allMatches(trimmed).length;
    final closeStyles = RegExp(
      r'</style\s*>',
      caseSensitive: false,
    ).allMatches(trimmed).length;
    if (openStyles != closeStyles) {
      errors.add(
        'Unbalanced <style> tags ($openStyles open vs $closeStyles close).',
      );
    }
    return SceneValidationResult(
      ok: errors.isEmpty,
      errors: List.unmodifiable(errors),
      sanitizedHtml: errors.isEmpty ? trimmed : '',
    );
  }

  /// 将模型编写的自包含 HTML 片段或完整 HTML 文档封装进离线 CSP + `window.storyHost` 沙盒文档。
  static String buildSandboxedSceneDocument({
    required String html,
    required Map<String, dynamic> initialState,
    required Map<String, String> cssVars,
    required bool dark,
    required bool generating,
    required bool paused,
    bool diagnostics = false,
  }) {
    final varsCss = StringBuffer(':root {\n');
    cssVars.forEach((k, v) {
      varsCss.writeln('  $k: $v;');
    });
    varsCss.writeln('  --dark: ${dark ? 1 : 0};');
    varsCss.writeln('}');

    final safeStateJson = jsonEncode(initialState).replaceAll('</', r'<\/');
    final safeVarsJson = jsonEncode(cssVars).replaceAll('</', r'<\/');

    // 支持完整 HTML 文档或轻量片段（<style> + markup + <script>）
    var headExtra = '';
    var bodyContent = html.trim();
    final headMatch = RegExp(
      r'<head\b[^>]*>([\s\S]*?)</head>',
      caseSensitive: false,
    ).firstMatch(bodyContent);
    if (headMatch != null) {
      headExtra = (headMatch.group(1) ?? '').replaceAll(
        RegExp(
          r'<meta\b[^>]*http-equiv\s*=\s*["'
          "'"
          r']?content-security-policy[^>]*>',
          caseSensitive: false,
        ),
        '',
      );
    }
    final bodyMatch = RegExp(
      r'<body\b[^>]*>([\s\S]*?)</body>',
      caseSensitive: false,
    ).firstMatch(bodyContent);
    if (bodyMatch != null) {
      bodyContent = bodyMatch.group(1) ?? '';
    } else if (headMatch != null) {
      bodyContent = bodyContent.replaceFirst(headMatch.group(0)!, '');
      bodyContent = bodyContent
          .replaceAll(RegExp(r'<!doctype[^>]*>', caseSensitive: false), '')
          .replaceAll(RegExp(r'</?html\b[^>]*>', caseSensitive: false), '');
    }

    return '''<!DOCTYPE html>
<html class="${dark ? 'dark' : 'light'}">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; connect-src 'none'; frame-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; font-src data:;" />
<style>
$varsCss
*, *::before, *::after { box-sizing: border-box; }
html, body {
  margin: 0;
  padding: 0;
  width: 100%;
  height: 100%;
  overflow: hidden;
  background: var(--bg);
  color: var(--ink);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Microsoft YaHei", sans-serif;
  -webkit-font-smoothing: antialiased;
  user-select: none;
}
</style>
<script>
(function() {
  var _debug=${diagnostics ? 'true' : 'false'};
  function _report(kind,detail) {
    if (_debug && window.__rpLog.length<50) window.__rpLog.push({kind:kind,detail:String(detail||'').slice(0,280)});
  }
  if (_debug) {
    window.__rpLog=[];
    window.addEventListener('error',function(e){
      if(e.target!==window){_report('resource',e.target.tagName+'#'+(e.target.id||''));}
      else {_report('script',String(e.message)+' @'+e.lineno+':'+e.colno);}
    },true);
    window.addEventListener('unhandledrejection',function(e){_report('promise',e.reason);});
    document.addEventListener('securitypolicyviolation',function(e){_report('blocked',e.violatedDirective);});
    if (document.fonts) document.fonts.addEventListener('loadingerror',function(){_report('font','load failed');});
  }
  var _state = $safeStateJson;
  var _vars = $safeVarsJson;
  var _dark = ${dark ? 'true' : 'false'};
  var _generating = ${generating ? 'true' : 'false'};
  var _paused = ${paused ? 'true' : 'false'};
  var _stateCbs = [];
  var _themeCbs = [];
  var _genCbs = [];
  var _pauseCbs = [];

  function _post(payload) {
    try {
      if (window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('storyHost', payload);
      }
    } catch (_) {}
  }

  function _clone(v) {
    try { return JSON.parse(JSON.stringify(v)); } catch (_) { return v || {}; }
  }

  window.storyHost = {
    getState: function() { return _clone(_state); },
    onState: function(cb) {
      if (typeof cb === 'function') {
        _stateCbs.push(cb);
        try { cb(_clone(_state)); } catch (e) { _report('callback',e); }
      }
      return function() {
        var i = _stateCbs.indexOf(cb);
        if (i >= 0) _stateCbs.splice(i, 1);
      };
    },
    setState: function(patch) {
      if (_paused || _generating || !patch || typeof patch !== 'object' || Array.isArray(patch)) return false;
      _state = Object.assign({}, _state, patch);
      _post({ type: 'set_state', patch: _clone(patch) });
      var snap = _clone(_state);
      for (var i = 0; i < _stateCbs.length; i++) {
        try { _stateCbs[i](snap); } catch (e) { _report('callback',e); }
      }
    return true;
    },
    sendAction: function(text, mode) {
      if (_generating || _paused) return false;
      var clean = (text == null ? '' : String(text)).trim();
      if (!clean) return false;
      _post({ type: 'send_action', text: clean, mode: mode || 'do' });
      return true;
    },
    fillInput: function(text, mode) {
      if (_generating || _paused) return false;
      var clean = (text == null ? '' : String(text)).trim();
      if (!clean) return false;
      _post({ type: 'fill_input', text: clean, mode: mode || 'do' });
      return true;
    },
    get theme() { return { dark: _dark, vars: _clone(_vars) }; },
    onTheme: function(cb) {
      if (typeof cb === 'function') {
        _themeCbs.push(cb);
        try { cb({ dark: _dark, vars: _clone(_vars) }); } catch (e) { _report('callback',e); }
      }
    },
    get isGenerating() { return _generating; },
    onGenerating: function(cb) {
      if (typeof cb === 'function') {
        _genCbs.push(cb);
        try { cb(_generating); } catch (e) { _report('callback',e); }
      }
    },
    get isPaused() { return _paused; },
    onPause: function(cb) {
      if (typeof cb === 'function') {
        _pauseCbs.push(cb);
        try { cb(_paused); } catch (e) { _report('callback',e); }
      }
    }
  };

  window.__storyHostPushState = function(nextState) {
    if (!nextState || typeof nextState !== 'object') return;
    _state = _clone(nextState);
    var snap = _clone(_state);
    for (var i = 0; i < _stateCbs.length; i++) {
      try { _stateCbs[i](snap); } catch (e) { _report('callback',e); }
    }
  };

  window.__storyHostPushTheme = function(dark, vars) {
    _dark = !!dark;
    if (vars && typeof vars === 'object') {
      _vars = _clone(vars);
      var root = document.documentElement;
      root.classList.toggle('dark', _dark);
      root.classList.toggle('light', !_dark);
      Object.keys(_vars).forEach(function(k) { root.style.setProperty(k, _vars[k]); });
      root.style.setProperty('--dark', _dark ? '1' : '0');
    }
    var payload = { dark: _dark, vars: _clone(_vars) };
    for (var i = 0; i < _themeCbs.length; i++) {
      try { _themeCbs[i](payload); } catch (e) { _report('callback',e); }
    }
  };

  window.__storyHostPushGenerating = function(flag) {
    _generating = !!flag;
    for (var i = 0; i < _genCbs.length; i++) {
      try { _genCbs[i](_generating); } catch (e) { _report('callback',e); }
    }
  };

  window.__storyHostPushPaused = function(flag) {
    _paused = !!flag;
    for (var i = 0; i < _pauseCbs.length; i++) {
      try { _pauseCbs[i](_paused); } catch (e) { _report('callback',e); }
    }
  };
})();
</script>
$headExtra
</head>
<body>
$bodyContent
</body>
</html>''';
  }
}
