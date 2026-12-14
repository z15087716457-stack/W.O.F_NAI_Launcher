// P0 only. Runs the two local fixtures in a disposable, offline Chromium profile.
// NODE_PATH points to playwright-core. No launcher bridge or user project input.
const { chromium } = require('playwright-core');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const os = require('node:os');

const fixtures = [
  {
    author: '<label>丹方 <input type="number" value="2"></label><button>保存配方</button>',
    player: '<button>投料</button>',
    start: { herbs: 11, pills: 0 },
    configure: 'return { cost: input }',
    action: 'return { herbs: state.herbs - recipe.cost, pills: state.pills + 1 }',
    expected: { herbs: 8, pills: 1 },
  },
  {
    author: '<label>星轨偏移 <input type="range" min="1" max="7"></label><button>刻录</button>',
    player: '<button>旋转星盘</button><output></output>',
    start: { phase: 6 },
    configure: 'return { step: input }',
    action: 'return { phase: (state.phase + recipe.step) % 8 }',
    expected: { phase: 1 },
  },
];

// Runs in the parent document. A single-purpose worker has no access to
// the view or the launcher. Only the host commits a completed result.
function host() {
  let frame;
  let paused = false;
  window.pause = value => paused = value;
  window.run = (body, payload) => new Promise((resolve, reject) => {
    const code = 'onmessage = ({data: {input, state, recipe}}) => postMessage((()=>{' + body + '})())';
    const url = URL.createObjectURL(new Blob([code], {type:'text/javascript'}));
    const worker = new Worker(url);
    URL.revokeObjectURL(url);
    const finish = (fn, value) => {
      clearTimeout(timer);
      worker.terminate();
      fn(value);
    };
    const timer = setTimeout(() => finish(reject, Error('timeout')), 750);
    worker.onerror = () => finish(reject, Error('error'));
    worker.onmessage = e => finish(resolve, e.data);
    worker.postMessage(payload);
  });
  window.mount = (html, body, payload) => {
    frame?.remove();
    frame = document.createElement('iframe');
    frame.sandbox = 'allow-scripts';
    frame.srcdoc = `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">` +
      html + '<script>document.querySelector("button").onclick=()=>parent.postMessage(Number(document.querySelector("input")?.value||0),"*")</script>';
    document.body.append(frame);
    window.result = null;
    window.onmessage = async event => {
      if (event.source !== frame.contentWindow || typeof event.data !== 'number') return;
      if (paused) { window.result = 'paused'; return; }
      window.result = await window.run(body, {...payload, input:event.data}).catch(e=>e.message);
    };
  };
}

async function openHost(browser) {
  const page = await browser.newPage({offline:true, viewport:{width:420,height:340}});
  page.setDefaultTimeout(6000);
  await page.route("https://workshop.test/",route => route.fulfill({contentType:"text/html", body:`<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; frame-src 'self'; worker-src blob:">`}));
  await page.goto("https://workshop.test/");
  await page.evaluate(host);
  return page;
}

async function play(page, args, edit=false) {
  await page.evaluate(params => window.mount(...params), args);
  const view = page.frameLocator('iframe');
  if (edit) await view.locator('input').evaluate(el=>el.value='3');
  await view.locator('button').click();
  await page.waitForFunction(()=>window.result !== null);
  return page.evaluate(()=>window.result);
}

async function main() {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'wof-p0-'));
  const browser = await chromium.launch({
    executablePath:process.env.WORKSHOP_CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless:true, args:['--disable-background-networking','--disable-gpu'],
  });
  try {
    for (const [i, fixture] of fixtures.entries()) {
      const file = path.join(dir, i+'.json');
      const page = await openHost(browser);
      const recipe = await play(page,[fixture.author,fixture.configure,{}],true);
      const payload = {recipe, state:fixture.start};
      const action = [fixture.player,fixture.action,payload];
      await page.setViewportSize({width:1080,height:760});
      await page.evaluate(()=>window.pause(true));
      assert.equal(await play(page,action),'paused');
      await page.evaluate(()=>window.pause(false));
      const result = await play(page,action);
      assert.deepEqual(result,fixture.expected);
      assert.deepEqual(await page.evaluate(([src,data])=>window.run(src,data),action.slice(1)),result);
      await fs.writeFile(file,JSON.stringify({state:result,recipe}));
      assert.equal(await play(page,[fixture.player,'while(true){}',payload]),'timeout');
      await page.close();
      const reopened = await openHost(browser);
      const restored = JSON.parse(await fs.readFile(file,'utf8'));
      assert.deepEqual(restored,{recipe,state:fixture.expected});
      const next = await play(reopened,[fixture.player,fixture.action,restored]);
      assert.deepEqual(next,await reopened.evaluate(([src,data])=>window.run(src,data),[fixture.action,restored]));
      await reopened.close();
      console.log('OK', {recipe, result, next});
      await fs.unlink(file);
    }
    await fs.rmdir(dir);
  } finally {
    await browser.close();
  }
}
if (require.main === module) main().catch(error=>{console.error(error); process.exitCode=1});
module.exports = {host, fixtures};
