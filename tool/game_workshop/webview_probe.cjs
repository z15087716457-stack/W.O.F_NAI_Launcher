// Same local fixtures and host as the Playwright test. The Windows driver
// restarts the actual WebView2 control between the two halves.
const {host, fixtures} = require('./runtime_probe.cjs');
const fs = require('node:fs');
const path = require('node:path');
const dir = '.dart_tool/workshop-p0/view';
fs.mkdirSync(dir, {recursive:true});
async function check(items, restored) {
  const assert = (yes, label) => { if (!yes) throw Error(label); };
  async function play(html, body, data) {
    const click = '<script>addEventListener("load",()=>{const input=document.querySelector("input"); if(input) input.value=3; document.querySelector("button").click()})</script>';
    window.mount(html + click, body, data);
    while (window.result === null) await new Promise(resolve=>setTimeout(resolve,10));
    return window.result;
  }
  const saves=[];
  for (const [i,f] of items.entries()) {
    const payload=restored?.[i] ?? {state:f.start,recipe:await play(f.author,f.configure,{})};
    window.pause(true);
    assert(await play(f.player,f.action,payload)==='paused','pause');
    window.pause(false);
    const state=await play(f.player,f.action,payload);
    assert(JSON.stringify(state)===JSON.stringify(await window.run(f.action,payload)),'view vs headless');
    if (!restored) assert(JSON.stringify(state)===JSON.stringify(f.expected),'gameplay');
    assert(await play(f.player,'while(true){}',payload)==='timeout','timeout');
    saves.push({state,recipe:payload.recipe});
  }
  return saves;
}
const html = '<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\'; worker-src blob:; frame-src \'self\'"><body><script>(' +
  host.toString() + ')();(' + check.toString() + ')(' + JSON.stringify(fixtures) +
  ',RESTORE_STATE).then(result=>window.chrome.webview.postMessage(JSON.stringify(result)),e=>window.chrome.webview.postMessage("error "+e.message))</script>';
const end = html.lastIndexOf('</script>');
const safe = html.slice(0,end).replaceAll('</script>', '<'+String.fromCharCode(92)+'/script>');
fs.writeFileSync(path.join(dir,'probe.html'),safe+'</script>');
