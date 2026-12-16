part of 'game_workshop_view.dart';

// A template emits normal, editable project source. The runtime needs no
// template registry and the player never receives this script.
extension _PageTemplates on _GameWorkshopViewState {
  List<UiMenuItem> _templateItems(GameProject p) {
    final l = context.l10n;
    return [
      for (final (kind, title, icon) in [
        ('empty', l.gwEmptyEditor, 'file'),
        ('form', l.gwFormEditor, 'list'),
        ('cards', l.gwCardsEditor, 'journal'),
        ('table', l.gwGridEditor, 'table'),
        ('graph', l.gwGraphEditor, 'graph'),
        ('gallery', l.gwMediaEditor, 'art'),
      ])
        UiMenuItem(
          label: title,
          glyph: _symbols[icon],
          onTap: () => _createEditor(p, kind, title, icon),
        ),
    ];
  }

  Future<void> _createEditor(
    GameProject p,
    String kind,
    String title,
    String icon,
  ) async {
    if (!_flush()) return;
    final l = context.l10n, program = p.program!, settings = program.settings;
    var name = title;
    for (var i = 2; program.editors.any((e) => e.title == name); i++) {
      name = '$title $i';
    }
    final existing = [
      for (final entry in settings.entries)
        if (kind == 'form'
            ? entry.value is Map
            : entry.value is List &&
                  (entry.value as List).every((row) => row is Map))
          entry.key,
    ];
    final version = p.revision;
    final sources = [
      l.gwNewBinding,
      for (final key in existing) '${l.gwBindExisting} · $key',
      if (kind == 'form' && settings.isNotEmpty)
        '${l.gwBindExisting} · ${l.gwBasic}',
    ];
    var source = 0;
    final done = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final valid =
              name.trim().isNotEmpty &&
              !program.editors.any((e) => e.title == name.trim());
          return StudioDialogFrame(
            title: l.gwBlankPage,
            glyph: _symbols[icon],
            width: 410,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label(l.gwPageName),
                UiTextInput(
                  value: name,
                  autofocus: true,
                  selectAll: true,
                  onChanged: (v) => refresh(() => name = v),
                ),
                if (!valid)
                  Text(
                    l.gwConflictName,
                    style: UiText.sans(12, color: ctx.ui.error),
                  ),
                if (kind != 'empty') ...[
                  const SizedBox(height: 18),
                  _label(l.gwSourceField),
                  for (final (i, caption) in sources.indexed)
                    UiBtn(
                      expand: true,
                      tone: i == source ? UiBtnTone.normal : UiBtnTone.ghost,
                      onTap: () => refresh(() => source = i),
                      children: [
                        UiGlyph(i == 0 ? UiGlyphs.plus : UiGlyphs.link),
                        Expanded(
                          child: Text(
                            caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (i == source)
                          UiGlyph(UiGlyphs.check, color: ctx.ui.accent),
                      ],
                    ),
                ],
              ],
            ),
            actions: [
              StudioDialogBtn(
                label: l.common_cancel,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                label: l.common_add,
                tone: StudioDialogBtnTone.primary,
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || done != true || project != p || p.revision != version) {
      return;
    }
    final id = const Uuid().v4();
    final newKey = 'page_${id.replaceAll('-', '')}';
    final field = source == 0 ? newKey : existing.elementAtOrNull(source - 1);
    final labels = {
      'save': l.common_save,
      'add': l.common_add,
      'delete': l.common_delete,
      'image': l.gwArtPick,
      'key': l.gwFieldKey,
      'basic': l.gwBasic,
      'labels': {
        'name': l.blocks_name,
        'value': l.mp_value,
        'from': 'A',
        'to': 'B',
        'relation': l.gwAssetLink,
        'description': l.gwFieldValue,
      },
      'value': l.gwFieldValue,
      'error': l.gwFieldError,
    };
    final options = jsonEncode({'kind': kind, 'field': field, 'ui': labels});
    final code = kind == 'empty'
        ? 'return "<p></p><hr><p>"+escape(${jsonEncode(l.gwEmptyEditor)})+"</p>"'
        : 'const {kind,field,ui}=$options;\n$_templateCode';
    _commitPage(p, () {
      if (source == 0 && kind != 'empty') {
        program.settings = {
          ...settings,
          newKey: kind == 'form'
              ? {'name': '', 'description': ''}
              : <dynamic>[],
        };
        undoSettings = null;
      }
      program.editors.add(GameEditor(id, name.trim(), code, icon: icon));
    });
    if (!conflict) _show(null, editor: id);
  }
}

// Keys and values come from the project's own schema. Field indices keep
// user text out of selector names. Nested values round-trip as JSON.
const _templateCode = r'''
const data=field===null?state:state[field], form=kind==='form', rows=form?[data]:data;
if (!Array.isArray(rows) || rows.some(r=>!r||typeof r!=='object'||Array.isArray(r))) return action?{error:ui.error}:'<p>'+escape(ui.error)+'</p>';
const keys=[...new Set(rows.flatMap(r=>Object.keys(r)))];
const cards=kind==='cards'||kind==='gallery', graph=kind==='graph';
const defaults=graph?{from:'',to:'',relation:''}:cards?{image:'',name:'',description:''}:{name:'',value:''};
const picture=v=>typeof v==='string'&&/^art:[a-f0-9]{64}$/.test(v);
const imageKey=cards?(keys.find(k=>rows.some(r=>picture(r[k])))||'image'):null;
const caption=k=>escape(Object.hasOwn(ui.labels,k)?ui.labels[k]:k);
const label=(r,k)=>Object.hasOwn(r,k)?r[k]:'';
if(action){
 const f=action.fields;
 for(const [i,r] of rows.entries())for(const [j,k] of keys.entries()){
  const v=f['v'+i+'_'+j];
  if(v===undefined||!Object.hasOwn(r,k))continue;
  const old=r[k];
  if(typeof old==='number'){
    if(!v.trim()||!Number.isFinite(+v))return {error:ui.error};
    r[k]=+v;
  }else if(typeof old==='string'||typeof old==='boolean')r[k]=v;
  else {
   try {r[k]=JSON.parse(v)}catch{return {error:ui.error}}
  }
 }
 const [op,index]=action.id.split(':');
 if(op==='remove')rows.splice(Number(index),1);
 if(op==='picture'&&action.picture)rows[Number(index)][imageKey]=action.picture;
 if(op==='add'){
   if(form){
     const key=f.key.trim();
     if(!key||Object.hasOwn(data,key)||key==='__proto__')return {error:ui.error};
     data[key]=f.value;
   }else rows.push(keys.length?Object.fromEntries(keys.map(k=>{
     const original=rows.find(r=>Object.hasOwn(r,k))[k];
     return [k,typeof original==='number'?0:typeof original==='boolean'?false:Array.isArray(original)?[]:original&&typeof original==='object'?{}:''];
   })):defaults);
 }
 return {label:ui.save,state};
}
const style='<style>form{display:grid;gap:16px}header,.row,footer{display:flex;align-items:center;gap:10px;flex-wrap:wrap}header{justify-content:space-between;border-bottom:1px solid var(--line);padding-bottom:14px}section{display:grid;gap:12px}article{padding:16px;display:grid;gap:10px;border:1px solid var(--line);border-radius:13px;background:var(--surface);min-width:0}label{display:grid;gap:4px;min-width:0;flex:1}label small{letter-spacing:.04em}input:not([type=checkbox]),textarea{width:100%}input[type=checkbox]{justify-self:start}img{object-fit:cover;width:100%;height:156px;border-radius:8px}.wall{grid-template-columns:repeat(auto-fit,minmax(min(235px,100%),1fr))}.save,.save:hover{background:var(--ink);color:Canvas}.save:hover{opacity:.86}.cover{position:relative;min-height:96px;display:grid;place-items:center;border:1px dashed var(--line);border-radius:10px}.cover button{position:absolute;bottom:8px;right:8px;background:Canvas}.node{flex:1;text-align:center;padding:10px;border-radius:8px;background:var(--surface)}.link{color:var(--gold)}td{min-width:118px;padding:5px}table{width:100%}th{text-align:left;font-weight:500;color:var(--muted);padding:5px}</style>';
function input(r,i,k,j){
 if(!Object.hasOwn(r,k))return '';
 const v=r[k], name=' name="v'+i+'_'+j+'"';
 if(typeof v==='boolean')return '<input type="checkbox"'+name+(v?' checked':'')+'>';
 const value=escape(typeof v==='string'?v:JSON.stringify(v));
 return value.length>50||value.includes('\n')?'<textarea rows="4"'+name+'>'+value+'</textarea>':'<input'+name+' value="'+value+'">';
}
const remove=i=>'<button data-action="remove:'+i+'">'+escape(ui.delete)+'</button>';
let html=style+'<form><header><small>'+escape(field===null?ui.basic:field.startsWith('page_')?ui.value:field)+' · '+(form?keys.length:rows.length)+'</small><button class="save" data-action="save">'+escape(ui.save)+'</button></header>';
if(kind==='table'&&rows.length){
 html+='<div style="overflow:auto"><table><thead><tr>'+keys.map(k=>'<th>'+caption(k)+'</th>').join('')+'<th></th></tr></thead><tbody>'+rows.map((r,i)=>'<tr>'+keys.map((k,j)=>'<td>'+input(r,i,k,j)+'</td>').join('')+'<td>'+remove(i)+'</td></tr>').join('')+'</tbody></table></div>';
}else{
 html+='<section class="'+(kind==='gallery'?'wall':'')+'">';
 for(const [i,r] of rows.entries()){
  html+='<article>';
  if(cards)html+='<div class="cover">'+(picture(r[imageKey])?'<img src="'+r[imageKey]+'">':'')+'<button data-picture data-action="picture:'+i+'">'+escape(ui.image)+'</button></div>';
  if(graph)html+='<div class="row"><b class="node">'+escape(label(r,keys[0])||'A')+'</b><span class="link">── '+escape(label(r,keys[2]))+' →</span><b class="node">'+escape(label(r,keys[1])||'B')+'</b></div>';
  html+=keys.map((k,j)=>k===imageKey||!Object.hasOwn(r,k)?'':'<label><small>'+caption(k)+'</small>'+input(r,i,k,j)+'</label>').join('');
  html+=(form?'':'<footer>'+remove(i)+'</footer>')+'</article>';
 }
 html+='</section>';
}
return html+'<footer>'+(form?'<input name="key" placeholder="'+escape(ui.key)+'"><input name="value" placeholder="'+escape(ui.value)+'">':'')+'<button data-action="add">＋ '+escape(ui.add)+'</button></footer></form>';
''';
