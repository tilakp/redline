/* Redline's tests: test/run.sh runs this file in the Mac app. DIR is a temporary folder that is a git repo.
   "fake" answers in place of the AI models and the clipboard. All other work (files, git) is real. */
const real = native.postMessage.bind(native), asked = [];
let clip = { text: '', html: '' }, ai = () => '[]';  // what the model answers
const fake = {
  ai: m => m.system === RULES_SYSTEM ? '[]' : ai(m), aiStop: () => true, ollamaModels: () => ['test-model'],
  copy: m => { clip = { text: m.text, html: m.html }; return true; }, paste: () => clip,
};
native.postMessage = m => { if (!fake[m.op]) return real(m); asked.push(m); return Promise.resolve().then(() => fake[m.op](m)); };

// no sound: the voice is a list of sentences, and the real voice does not accept this class
const said = []; let speak = u => { said.push(u.text.trim()); Promise.resolve().then(() => u.onend()); };
Object.defineProperty(window, 'speechSynthesis', { value: { speak: u => speak(u), cancel() {} } }); window.SpeechSynthesisUtterance = class { constructor(text) { this.text = text; } };

const lost = []; addEventListener('unhandledrejection', e => lost.push(String(e.reason)));
let count = 0; const bad = [];
const is = (name, got, want = true) => {
  count++; const a = JSON.stringify(got), b = JSON.stringify(want);
  if (a !== b) bad.push(`FAILED ${name}\n  result: ${a}\n  expected: ${b}`);
};
const test = async (name, f) => {
  Object.assign(prefs, { track: false, style: false, styleOff: [], styleWords: '', focus: '', count: false, hideComments: true, aiProvider: 'claude', draftsDir: DIR }); buildStyleRe();
  ai = () => '[]'; asked.length = 0;
  try { await f(); } catch (e) { count++; bad.push(`FAILED ${name}\n  ${e.message || e} (line ${e.line})`); }
};
const put = (path, text) => real({ op: 'write', path, text }), disk = path => real({ op: 'read', path });
const until = async f => { for (let i = 0; i < 100 && !f(); i++) await new Promise(g => setTimeout(g, 50)); return !!f(); };
async function open(name, text) { const path = `${DIR}/${name}`; await put(path, text); await openPath(path); return path; }
function select(words, caretAtEnd) {
  const map = textMap(), i = map.text.indexOf(words), r = mapRange(map, i, i + words.length); if (i < 0) throw new Error(`no "${words}"`);
  if (caretAtEnd) r.collapse(false);
  editor.focus(); getSelection().removeAllRanges(); getSelection().addRange(r);
}
const type = text => { if (tracking()) { pushUndo(); trackedInsert(text); onEdited(); } else document.execCommand('insertText', false, text); };
const key = (k, shiftKey = false) => document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: k, shiftKey, bubbles: true, cancelable: true }));
const paste = (text, html = '') => { const d = new DataTransfer(); d.setData('text/plain', text); d.setData('text/html', html); editor.dispatchEvent(new ClipboardEvent('paste', { clipboardData: d, bubbles: true, cancelable: true })); };
const pause = () => new Promise(f => setTimeout(f, 100));  // between two actions: each action is one undo step
// the text with the cursor as "|", or with the selection in ⟦ ⟧
async function set(text) {
  const raw = text.replace(/[|⟦⟧]/g, ''), a = text.search(/[|⟦]/), b = text.includes('⟧') ? text.indexOf('⟧') - 1 : a;
  await open(`set-${++files}.md`, raw); editor.focus(); if (raw) mapSel(a, b);
}
const get = () => { const { t, a, b } = selLines(); return t.slice(0, a) + (a === b ? '|' : `⟦${t.slice(a, b)}⟧`) + t.slice(b); };
let files = 0;
const changes = () => [...editor.querySelectorAll('ins.tc, del.tc')];
const mail = 'Hi Tom,\n\nThe trade show are on 9 June. Dana needs 3 people.\n\nThanks,\nSam\n';

async function run() {
  await test('file format', async () => {
    const raw = 'One {==two==}{>>Why?<<}{>>Claude: Because.<<} three{>>A point.<<} {--old--}{++new++}.\n\n<!-- resolved-comments\n{"quote":"x","thread":["y"],"by":"you","date":"2026-12-03"}\n-->\n';
    await open('format.md', raw);
    is('a file with all marks stays the same', joinDoc(serialize(), resolvedLog), raw);
    is('comments in the text', [anchors().length, resolvedLog.length], [2, 1]);
    is('clean text', plain(serialize()), 'One two three new.\n');
  });

  await test('save', async () => {
    const a = await open('save-a.md', 'One.\n'), b = await open('save-b.md', 'Other.\n');
    await openPath(a); select('One.', true); type(' Two.'); await flushSave();
    is('typed text is saved', [await disk(a), dirty], ['One. Two.\n', false]);
    type(' Three.'); await openPath(b);
    is('text typed just before another file opens is saved', [await disk(a), serialize(), await disk(b)], ['One. Two. Three.\n', 'Other.\n', 'Other.\n']);
  });

  await test('review', async () => {
    const p = await open('review.md', 'We ship in spring. The price is low.\n');
    await put(p, 'We ship in April. The price is fair.\n'); await poll();
    is('a change on disk opens the review', [mode, segs.filter(s => s.eq === undefined).length], ['review', 2]);
    segs.find(s => s.ins === 'April').d = 'a'; segs.find(s => s.ins === 'fair').d = 'r'; await finishReview(null);
    is('one change accepted, one rejected', [mode, await disk(p)], ['write', 'We ship in April. The price is low.\n']);
  });

  await test('the work for one comment is one change', async () => {
    const parts = (a, b) => diffSegments(a, b).filter(s => s.eq === undefined).map(s => [s.del, s.ins]);
    is('changed words', parts('Dana needs {==3 people==}{>>Make it 4.<<} now.', 'Dana needs 4 people now.'), [['{==3 people==}{>>Make it 4.<<}', '4 people']]);
    is('same words', parts('A {==b==}{>>Why?<<} c.', 'A b c.'), [['{==b==}{>>Why?<<}', 'b']]);
    is('a reply', parts('A {==b==}{>>Why?<<} c.', 'A {==b==}{>>Why?<<}{>>Claude: So.<<} c.'), [['', '{>>Claude: So.<<}']]);
    is('other changes stay apart', parts('One two {==three==}{>>3?<<} four five six.', 'Uno two 3 four five seis.').length, 3);
    is('a mark without its other half', parts('A {== b c d.', 'A b x d.'), [['{== ', ''], ['c', 'x']]);
  });

  await test('change on disk while you type', async () => {
    const p = await open('conflict.md', 'One.\n'); select('One.', true); type(' Two.');
    await put(p, 'Other text.\n'); await poll();
    is('your text is kept', [$('#banner').hidden, getBackup().text], [false, 'One. Two.\n']);
    await $('#restoreBtn').onclick();
    is('your text comes back', [mode, await disk(p), $('#banner').hidden], ['write', 'One. Two.\n', true]);
  });

  await test('the look of Markdown', async () => {
    const drawn = name => [...CSS.highlights.get(name) || []].map(String), path = await open('look.md', '# Plan for March\n\nSee [the plan](https://example.com) and **two** more_or_less words.\n');
    const marks = ['# ', '[', '](https://example.com)', '**', '**']; is('while you write', [drawn('head'), drawn('md')], [['Plan for March'], marks]);
    await put(path, (await disk(path)).replace('March', 'April')); await poll(); is('the same in a review, but a change keeps its colors', [mode, drawn('head'), drawn('md')], ['review', ['Plan for '], marks]);
    await finishReview('a'); is('after it', drawn('head'), ['Plan for April']);
  });

  await test('moved file', async () => {
    await open('moved.md', 'Text.\n'); await git('add', 'moved.md'); await git('commit', '-qm', 'add'); await git('mv', 'moved.md', 'moved-2.md'); await poll();
    is('a warning shows', $('#missing').hidden, false);
    select('Text.', true); type(' More.'); await flushSave();
    await git('mv', 'moved-2.md', 'moved.md'); await poll(); await until(() => !dirty);
    is('the file is back: the warning goes away and your text is saved', [$('#missing').hidden, await disk(`${DIR}/moved.md`)], [true, 'Text. More.\n']);
    await git('commit', '-qam', 'more'); await git('mv', 'moved.md', 'moved-2.md'); await poll(); select('More.', true); type(' Mine.'); await flushSave();
    await put(`${DIR}/moved.md`, 'Another text.\n'); await poll(); await until(() => !busy);
    is('a different file is back: no text is lost', [await disk(`${DIR}/moved.md`), getBackup().text], ['Another text.\n', 'Text. More. Mine.\n']);
    $('#discardBtn').click();
  });

  await test('typing', async () => {
    const enter = () => key('Enter'), tab = () => key('Tab'), back = () => key('Tab', true), bold = () => toggleMark('**'), italic = () => toggleMark('_');
    for (const [name, before, act, after] of [
      ['a bullet', '- one|\n', enter, '- one\n- |\n'], ['a nested bullet', '- a\n    * b|\n', enter, '- a\n    * b\n    * |\n'], ['a checkbox', '- [x] done|\n', enter, '- [x] done\n- [ ] |\n'], ['a quote', '> a|\n', enter, '> a\n> |\n'],
      ['a number', '1. one|\n2. two\n3. three\n\nEnd\n', enter, '1. one\n2. |\n3. two\n4. three\n\nEnd\n'], ['a number, not in order', '9. one|\n    - a\n10. two\n12. x\n', enter, '9. one\n10. |\n    - a\n11. two\n12. x\n'],
      ['an empty item ends the list', '- one\n- |\n', enter, '- one\n|\n'], ['the end of a file with no new line', '- one\n- |', enter, '- one\n|'], ['the cursor in the mark', '-| one\n', enter, '-\n| one\n'],
      ['text', 'One| two\n', enter, 'One\n| two\n'], ['an empty file', '|', enter, '\n|'], ['a selection', 'One ⟦two\nthree⟧ four\n', enter, 'One \n| four\n'],
      ['Tab', '- one\n- t|wo\n', tab, '- one\n    - t|wo\n'], ['⇧Tab', '- one\n  - t|wo\n', back, '- one\n- t|wo\n'], ['Tab, more items', '- a\n⟦- b\n- c⟧\n', tab, '- a\n    ⟦- b\n    - c⟧\n'], ['Tab in text', 'a|b\n', tab, 'a\t|b\n'],
      ['bold', 'one ⟦two⟧ three\n', bold, 'one **⟦two⟧** three\n'], ['bold off', 'one **⟦two⟧** three\n', bold, 'one ⟦two⟧ three\n'], ['the word at the cursor', 'one tw|o three\n', bold, 'one **tw|o** three\n'], ['no word', 'one | three\n', bold, 'one **|** three\n'],
      ['each line', '⟦# Title\n\n- one\n- two⟧\n', bold, '# **⟦Title**\n\n- **one**\n- **two⟧**\n'], ['each line, off', '# **⟦Title**\n\n- **one**\n- **two⟧**\n', bold, '# ⟦Title\n\n- one\n- two⟧\n'], ['at the start of a heading', '|# Title\n', bold, '# **|Title**\n'], ['at the start of an empty item', '|- \n', bold, '- **|**\n'], ['bold words in it', '⟦One **two** three⟧ four\n', bold, '**⟦One two three⟧** four\n'],
      ['italic in bold', 'one **⟦two⟧** three\n', italic, 'one **_⟦two⟧_** three\n'], ['italic with a star, off', 'one *⟦two⟧* three\n', italic, 'one ⟦two⟧ three\n'], ['three stars, off', '***⟦two⟧***\n', bold, '*⟦two⟧*\n'],
      ['a link on the selected words', 'See ⟦the plan ⟧now\n', () => paste('https://example.com/a_(b)'), 'See [the plan](https://example.com/a_%28b%29)| now\n'],
      ['rich text', 'A | c\n', () => paste('x', '<p>One</p><ul><li>two</li></ul>'), 'A One\n\n- two| c\n'],
    ]) { await set(before); act(); is(name, [get(), editor.querySelectorAll('div').length], [after, 0]); }
    await open('marks.md', '1. one\n2. We {==ship==}{>>When?<<} it.\n'); select('ship'); bold(); is('bold in a comment', serialize(), '1. one\n2. We {==**ship**==}{>>When?<<} it.\n');
    select('one', true); enter(); is('the comment stays when the numbers change', serialize(), '1. one\n2. \n3. We {==**ship**==}{>>When?<<} it.\n');
    prefs.track = true; await set('1. one|\n2. two\n'); enter(); type('new'); is('with Track changes', serialize(), '1. one{++\n2. new++}\n2. two\n'); prefs.track = false;
    await open('lines.md', 'First.\n'); select('First.', true); enter(); enter(); type('## Costs'); openHeadings(); is('a heading that you just typed', $('#pickList').textContent, 'Costs'); closePicker();
  });

  await test('undo', async () => {
    await set('1. one|\n2. two\n'); type(' more'); await pause(); mapSel(3, 3); mapSel(11, 11); key('Enter'); await pause(); const after = serialize();
    editUndo(); await pause(); is('Return in a list is one step', [after, serialize()], ['1. one more\n2. \n3. two\n', '1. one more\n2. two\n']);
    editUndo(); await pause(); is('then the typed text', serialize(), '1. one\n2. two\n'); editRedo(); await pause(); editRedo(); await pause(); is('redo', serialize(), after);
    await open('next.md', 'Other.\n'); select('Other.', true); type(' x'); await pause(); editUndo(); await pause(); editUndo(); await pause(); is('the steps of the last file are gone', serialize(), 'Other.\n'); editRedo(); await pause(); editRedo(); await pause(); is('also for redo', serialize(), 'Other. x\n');
    await set('⟦- **one**\n- two⟧\n'); toggleMark('**'); await pause(); editUndo(); await pause(); is('bold on two lines is one step', serialize(), '- **one**\n- two\n');
  });

  await test('a save keeps the tags and the date of the file', async () => {
    const sh = command => real({ op: 'git', dir: DIR, args: ['-c', `alias.sh=!${command}`, 'sh'] });  // git can start a command
    await put(`${DIR}/real.md`, 'One.\n'); await sh('ln -s real.md link.md; xattr -w com.apple.metadata:_kMDItemUserTags "(Red)" real.md; chmod 640 real.md; touch -t 202501021000 real.md');
    await openPath(`${DIR}/link.md`); select('One.', true); type(' Two.'); await flushSave();
    is('also through a link', (await sh('readlink link.md; cat real.md; stat -f "%SB %Sp" -t %Y real.md; xattr real.md')).split('\n').slice(0, 4), ['real.md', 'One. Two.', '2025 -rw-r-----', 'com.apple.metadata:_kMDItemUserTags']);
    const day = await real({ op: 'stat', path: `${DIR}/link.md` }); is('the date of the last change', Math.abs(Date.now() - day) < 60000);
  });

  await test('the start of the app', async () => {
    const last = await open('last.md', 'Last.\n'), path = `${DIR}/finder.md`; await put(path, 'Finder.\n');
    wanted = null; await Promise.all([openPath(path), openLast()]); is('a file from Finder wins', handle.name, 'finder.md');
    await openPath(last); wanted = null; await Promise.all([openLast(), openPath(path)]); is('also if it comes later', handle.name, 'finder.md');
    wanted = null; await openLast(); await opening; is('without a file from Finder', handle.name, 'finder.md');
  });

  await test('a file that cannot open', async () => {
    const a = await open('stays.md', 'One.\n'); select('One.', true); type(' Two.');
    for (const name of ['old.txt', 'not-there.md', '.git']) {
      await openPath(`${DIR}/${name}`); is(`${name}: your file stays open`, [handle.name, document.title, $('#status').textContent.split(name).length - 1], ['stays.md', 'stays.md · Redline', 1]);
    }
    is('your text is saved', await disk(a), 'One. Two.\n'); type(' Three.'); await flushSave(); is('also the next words', await disk(a), 'One. Two. Three.\n');
    is('the file at the next start', (await kv('handle')).path, a);
  });

  await test('the cursor is where you stopped', async () => {
    const a = await open('stop-a.md', 'One.\n\nTwo.\n'), b = await open('stop-b.md', 'Other.\n'); await openPath(a); is('a new file', get(), '|One.\n\nTwo.\n');
    select('One.', true); type(' More.'); await flushSave(); await openPath(b); await openPath(a); is('the same place', [get(), document.activeElement.id], ['One. More.|\n\nTwo.\n', 'editor']);
    await put(a, 'One. More.\n\nTwo, three.\n'); await poll(); await finishReview('a'); is('also after a review', get(), 'One. More.|\n\nTwo, three.\n');
  });

  await test('track changes', async () => {
    await open('track.md', 'We ship in spring.\n'); prefs.track = true;
    select('spring'); type('April');
    is('a typed change', serialize(), 'We ship in {--spring--}{++April++}.\n');
    editUndo(); is('undo', serialize(), 'We ship in spring.\n');
    editRedo(); decide(changes(), true); is('accept', serialize(), 'We ship in April.\n');
    editUndo(); decide(changes(), false); is('undo, then reject', serialize(), 'We ship in spring.\n');
  });

  await test('comments', async () => {
    const p = await open('comments.md', 'We ship in spring.\n');
    select('spring'); startComment(); $('#pop textarea').value = 'Which month?'; finishComment(true);
    is('a new comment', serialize(), 'We ship in {==spring==}{>>Which month?<<}.\n');
    resolveAnchor(anchors()[0]); await flushSave(); await until(() => !busy);
    const log = JSON.parse((await disk(p)).match(/\n(\{.*\})\n/)[1]);
    is('a resolved comment is in the log', [serialize(), log.quote, log.thread, log.by], ['We ship in spring.\n', 'spring', ['Which month?'], 'you']);
  });

  await test('a half-written comment is not lost', async () => {
    const body = 'We ship in spring this year.\n', done = 'We ship in spring {==this year==}{>>half<<}.\n', box = $('#pop');
    const write = (words, text) => { select(words); startComment(); box.querySelector('textarea').value = text; };
    let p = await open('half.md', body); write('this year', 'half'); const q = await open('other.md', 'Other.\n');
    is('another file opens', [await disk(p), await disk(q), serialize(), box.hidden], [done, 'Other.\n', 'Other.\n', true]);
    p = await open('half-2.md', body); write('this year', 'half'); write('spring', ''); is('a second comment', [serialize(), box.hidden], [done, false]); finishComment(false);
    p = await open('half-3.md', body); write('this year', 'half'); await put(p, body.replace('spring', 'April')); await poll(); finishComment(true);
    is('a review starts: the box stays open', [mode, box.hidden, $('#status').textContent], ['review', false, '· Finish the review first.']);
    await finishReview('a'); finishComment(true); await pause(); is('after the review it goes on its words', await disk(p), done.replace('spring', 'April'));
    p = await open('half-4.md', body); write('this year', 'half'); let seen; fake.claude = async () => { seen = await disk(p); return JSON.stringify({ result: 'Done.', session_id: 's' }); };
    await askClaude('Address my comment.'); delete fake.claude; is('Claude sees it', [seen, box.hidden], [done, true]);
    const thread = 'We ship in {==spring==}{>>Which month?<<} this year.\n', more = thread.replace('<<}', '<<}{>>half<<}');
    const reply = () => { showPanel(true); [...$('#panelList').querySelectorAll('button')].find(b => b.textContent === 'Reply').click(); type('half'); };
    p = await open('half-5.md', thread); reply(); await open('other-2.md', 'Other.\n'); is('a reply: another file opens', [await disk(p), serialize()], [more, 'Other.\n']);
    p = await open('half-6.md', thread); reply(); await put(p, thread.replace('We', 'We will')); await poll(); await finishReview('a'); await until(() => !dirty && !busy);
    is('a reply: after the review it is in its thread', await disk(p), more.replace('We', 'We will'));
  });

  await test('resolved comments', async () => {
    const entry = n => JSON.stringify({ quote: `q${n}`, thread: [`c${n}`], by: 'you', date: '2026-12-03' }), body = 'We ship in {==spring==}{>>Which month?<<}.\n';
    const p = await open('resolved.md', `${body}\n<!-- resolved-comments\n${[1, 2, 3].map(entry).join('\n')}\n-->\n`);
    const click = (name, i = 0) => [...$('#panelList').querySelectorAll('button')].filter(b => b.textContent === name)[i].click();
    const inFile = async () => { await until(() => !busy && !dirty); return (await disk(p)).match(/q\d/g) || []; };
    select('We', true); type(' all'); await pause();
    click('Delete', 1); is('delete one', [await inFile(), $('#status').textContent], [['q1', 'q3'], '· Comment deleted. ⌘Z brings it back.']);
    editUndo(); is('undo brings it back', await inFile(), ['q1', 'q2', 'q3']);
    editUndo(); await pause(); is('then undo removes what you typed before', serialize(), body);
    click('Delete all'); await inFile(); is('delete all removes the block from the file', await disk(p), body);
    editUndo(); is('undo brings all back', await inFile(), ['q1', 'q2', 'q3']); editRedo(); is('redo', await inFile(), []); editUndo();
    click('Resolve'); is('resolve', [anchors().length, (await inFile()).length, resolvedLog.length], [0, 3, 4]);
    editUndo(); await inFile(); is('undo opens the comment again', [serialize(), resolvedLog.length], [body, 3]);
    await put(p, (await disk(p)).replace('We ship', 'We will ship')); await poll();
    is('no delete in a review', [mode, $('#panelList').textContent.includes('Delete')], ['review', false]); await finishReview('a');
  });

  await test('the side bar', async () => {
    await open('side.md', 'We ship in {==spring==}{>>Which month?<<}{>>Claude: Is it April?<<}.\n'); showPanel(true, 'claude'); chatAdd({ who: 'claude', text: '**Yes**, it is.' });
    const mouse = (type, e, x = 0, y = 0) => e.dispatchEvent(new MouseEvent(type, { clientX: 500 + x, clientY: 400 + y, bubbles: true, cancelable: true }));
    const drag = (e, x, y) => { mouse('mousedown', e); mouse('mousemove', window, x, y); mouse('mouseup', window, x, y); mouse('mousemove', window); };
    const width = () => [$('#panel').offsetWidth, Math.round(innerWidth - $('#wrap').getBoundingClientRect().right + parseFloat(getComputedStyle($('#wrap')).paddingRight)) - 32], input = $('#chatInput');
    const was = width(); drag($('#panelGrip'), -100, 0); is('drag the edge: the side bar is wider, and the text makes room', [was, width(), prefs.panel], [[380, 380], [480, 480], 480]);
    drag($('#panelGrip'), -5000, 0); is('the text keeps its room', width()[0], innerWidth - 380); mouse('dblclick', $('#panelGrip')); is('a double click brings back the default', [width()[0], 'panel' in prefs], [380, false]);
    drag($('#askGrip'), 0, -100); is('drag the line: the request box is higher', [input.offsetHeight, prefs.ask], [164, 164]); mouse('dblclick', $('#askGrip'));
    input.value = 'One line.\n'.repeat(8); const high = input.offsetHeight; input.value = 'One line.\n'.repeat(99); is('the box grows with the text, but only to half of the window', [high > 150 && high < 300, input.offsetHeight], [true, Math.round(innerHeight / 2)]); input.value = '';
    const font = e => getComputedStyle(e).fontFamily; prefs.font = 'serif'; applyPrefs(); select('We ship'); startComment();
    is('comments and chat have the font of the text', [$('#chatList p'), input, $('#panel .c'), $('#pop textarea')].map(e => font(e) === font(editor) && font(e).startsWith('Charter')), [true, true, true, true]); finishComment(false); delete prefs.font; applyPrefs();
    is('the marks in an answer are dim', [...CSS.highlights.get('chatmd')].map(String), ['**', '**']);
    select('We ship'); startComment(); $('#pop textarea').style.width = '400px'; $('#pop textarea').style.height = '150px'; finishComment(false);
    select('We ship'); startComment(); is('the comment box keeps the size that you gave it', [$('#pop textarea').offsetWidth, $('#pop textarea').offsetHeight], [400, 150]); finishComment(false); delete prefs.note;
  });

  await test('compare and paste edits', async () => {
    is('word diff', compareMarkup('The cat sat.', 'The dog sat.'), 'The {--cat--}{++dog++} sat.');
    is('comments stay', compareMarkup('A {==cat==}{>>Why?<<} sat.', 'A dog sat.').includes('{>>Why?<<}'));
    await open('paste.md', 'First line.\n\nThe cat sat here.\n'); clip = { text: 'The dog sat here.', html: '' };
    select('The cat sat here.'); await pasteEdits();
    is('paste edits', serialize(), 'First line.\n\nThe {--cat--}{++dog++} sat here.\n');
  });

  await test('find and replace', async () => {
    await open('find.md', 'A cat, a cat and a dog.\n'); $('#findIn').value = 'cat'; $('#replIn').value = 'fox';
    replaceAll(); is('replace all', serialize(), 'A fox, a fox and a dog.\n');
    prefs.track = true; $('#findIn').value = 'dog'; replaceAll(); is('with track changes', serialize(), 'A fox, a fox and a {--dog--}{++fox++}.\n');
    closeFind();
  });

  await test('email', async () => {
    await open('email.md', '# Plan\n\nText with **bold**, _italic_ and a [link](https://example.com).\n\n- one\n- two{>>Why?<<}\n\n{--Old--}{++New++} end.\n');
    await copyForEmail();
    is('copy', clip.html, '<h1>Plan</h1>\n<p>Text with <strong>bold</strong>, <em>italic</em> and a <a href="https://example.com">link</a>.</p>\n<ul><li>one</li><li>two</li></ul>\n<p>New end.</p>');
    const html = t => mdToHtml(t).replace(/ style="[^"]*"/g, '').replace(/\n/g, '');
    is('lines and empty lines', html('Hi Tom,\nThanks for the call.\n\nSam\n'), '<p>Hi Tom,<br>Thanks for the call.</p><p>Sam</p>');
    is('lists in lists', html('- a\n    - b\n- [x] c\n\n1. d\n\n2. e\n\nText.\n\n3. f\n'), '<ul><li>a<ul><li>b</li></ul></li><li>☑ c</li></ul><ol><li>d</li><li>e</li></ol><p>Text.</p><ol start="3"><li>f</li></ol>');
    is('a table', html('| a | b |\n|---|---|\n| 1 | **2** |\n'), '<table><tr><th>a</th><th>b</th></tr><tr><td>1</td><td><strong>2</strong></td></tr></table>');
    is('a link address without marks', html('See https://example.com/a_b_c.\n'), '<p>See <a href="https://example.com/a_b_c">https://example.com/a_b_c</a>.</p>');
    is('from Gmail', htmlToMarkdown('<div>Hi Tom,</div><div><br></div><div>The <b>price</b> is low.</div><div><br></div><div>Thanks,</div><div>Sam</div>'), 'Hi Tom,\n\nThe **price** is low.\n\nThanks,\nSam');
    is('from Outlook', htmlToMarkdown('<p class=MsoNormal>Hi Tom,</p><p class=MsoNormal><o:p>&nbsp;</o:p></p><p class=MsoNormal>Thanks,</p><p class=MsoNormal>Sam</p>'), 'Hi Tom,\n\nThanks,\nSam');
    is('from Google Docs', htmlToMarkdown('<b style="font-weight:normal"><p style="margin-bottom:0pt">Hi</p><br><ul><li><p>a</p></li><ul><li><p><span style="font-weight:700">b</span></p></li></ul></ul></b>'), 'Hi\n\n- a\n    - **b**');
    is('from Word', htmlToMarkdown('<p>Intro</p><p style="mso-list:l0 level1 lfo1"><span style="mso-list:Ignore">·<span>&nbsp;</span></span>One</p><p style="mso-list:l0 level2 lfo1"><span style="mso-list:Ignore">o</span>Two</p><p>End</p>'), 'Intro\n\n- One\n    - Two\n\nEnd');
    is('rich text becomes Markdown', htmlToMarkdown('<h2>Plan</h2><p>Text with <b>bold</b> and <a href="https://example.com">a link</a>.</p><ul><li>one</li><li>two</li></ul>'), '## Plan\n\nText with **bold** and [a link](https://example.com).\n\n- one\n- two');
  });

  await test('copy, cut and paste', async () => {
    const copy = async type => { clip = { html: '' }; const d = new DataTransfer(); editor.dispatchEvent(new ClipboardEvent(type, { clipboardData: d, bubbles: true, cancelable: true })); await pause(); return [d.getData('text/plain'), clip.html]; };
    await set('A **bold** ⟦word or two⟧.\n\n- one\n- two\n'); is('some words are plain text', await copy('copy'), ['word or two', '']);
    await set('A ⟦**bold** word⟧.\n'); is('formatted words', await copy('copy'), ['**bold** word', '<strong>bold</strong> word']);
    await set('⟦One.\n\n- two⟧\n'); is('paragraphs', await copy('copy'), ['One.\n\n- two', '<p>One.</p>\n<ul><li>two</li></ul>']);
    const text = 'One {==two==}{>>Why?<<} {--x--}{++y++}.\n\nEnd.\n'; await open('move.md', text); select('One two y.'); const [plainText] = await copy('cut'); is('cut', [plainText, serialize()], ['One two y.', '\n\nEnd.\n']);
    select('End.', true); paste(plainText); is('the comment and the change go with the text', [serialize(), get()], ['\n\nEnd.One {==two==}{>>Why?<<} {--x--}{++y++}.\n', '\n\nEnd.One two y.|\n']);
    editUndo(); is('undo', serialize(), '\n\nEnd.\n'); editUndo(); is('undo the cut', serialize(), text);
    select('tw', true); paste(plainText); is('not in another comment', serialize(), text.replace('{==two==}', '{==twOne two y.o==}'));
    await open('move-2.md', text); select('End.'); await copy('cut'); is('cut without comments', serialize(), text.replace('End.', '')); paste('End.'); is('paste it again', serialize(), text);
    clip = { text: 'plain', html: '<b>plain</b>' }; select('End.'); await pastePlain(); is('paste as plain text', serialize(), text.replace('End.', 'plain'));
  });

  await test('check before you send', async () => {
    const shown = () => $('#sendbar').hidden ? '' : $('#sendbar span').textContent;
    await open('send.md', 'Hi [name],\n\nWe {==ship==}{>>When?<<} in {--May--}{++June++}. Cost: TBD, see [the plan](https://example.com) and [1].\n\nThanks\n');
    await copyForEmail(); is('what is not ready', shown(), '1 open comment, 1 tracked change (the copy has the new text), “[name]”, “TBD”');
    for (let i = 0; i < 3; i++) $('#sendShow').click(); is('Show goes to each of them', String(getSelection()), '[name]');
    document.execCommand('insertText', false, 'Tom'); refreshMarks(); is('the list gets shorter', shown(), '1 open comment, 1 tracked change (the copy has the new text), “TBD”');
    select('Thanks'); await copyForEmail(); is('only the part that you copied', [clip.text, shown()], ['Thanks', '']);
  });

  await test('the New button', async () => {
    const p = await open('old-draft.md', 'One.\n'); select('One.', true); type(' Two.'); $('#newBtn').click(); await until(() => handle.path !== p);
    is('an empty draft, and the old one is saved', [handle.name, serialize(), await disk(p)], [`${new Date().toLocaleDateString('sv')} draft.md`, '', 'One. Two.\n']);
  });

  await test('drafts', async () => {
    prefs.draftsDir = DIR + '/drafts'; const day = new Date().toLocaleDateString('sv'), list = () => [...$('#pickList').children].filter(b => !b.hidden).map(b => b.firstChild.textContent);
    await newDraft(); is('a new draft', [handle.name, get()], [`${day} draft.md`, '|']);
    insert('# Budget\n\nFor Dana and the team.'); await newDraft(); is('another one', [handle.name, serialize()], [`${day} draft 2.md`, '']);
    await newDraft(); is('an empty draft is used again', handle.name, `${day} draft 2.md`); insert('Hi Tom,\n\nSee **you** soon.');
    await newDraft(); await openDrafts(); is('the list: the last one first', list(), ['Hi Tom, See you soon.', 'Budget']);
    $('#pickFind').value = 'dana team'; $('#pickFind').dispatchEvent(new Event('input')); is('search in the text', [list(), $('#pickList button:not([hidden]) .info').textContent], [['Budget'], '# Budget For Dana and the team.']);
    key('Enter'); await until(() => !getSelection().isCollapsed); is('Return opens the first one, at the word that you searched', get(), '# Budget\n\nFor ⟦Dana⟧ and the team.');
    await git('add', '.'); await git('commit', '-qm', 'budget'); chat.msgs = []; chatNote('A note'); const to = `${DIR}/drafts/budget é.md`; fake.save = () => to; await moveFile();
    is('a new name', [handle.path, await disk(to), await real({ op: 'exists', path: `${DIR}/drafts/${day} draft.md` }), chat.msgs.length, mode], [to, '# Budget\n\nFor Dana and the team.', false, 1, 'write']);
    await git('add', '.'); await git('commit', '-qm', 'renamed'); await openVersions(); is('the versions before the new name', $('#pickList').textContent.replace(/[\d: -]{16}/g, ''), 'renamedbudget');
    $('#pickList').lastChild.click(); await until(() => $('#status').textContent.includes('No differences')); is('open one of them', $('#status').textContent, '· No differences.');
    prefs.draftsDir = DIR + '/gone'; fake.folder = () => DIR; await newDraft(); is('the folder is not there any more', [prefs.draftsDir, handle.path], [DIR, `${DIR}/${day} draft.md`]);
  });

  await test('read aloud, links and print', async () => {
    const links = []; fake.link = m => links.push(m.url);
    await open('aloud.md', '# Plan\n\nWe **ship** it. See [the plan](https://example.com/x).\n\n- Dana_Lee is here\n');
    readAloud(); await until(() => !reading); is('each sentence, without the marks', said.splice(0), ['Plan', 'We ship it.', 'See the plan.', 'Dana_Lee is here']);
    select('the plan', true); readAloud(); await until(() => !reading); is('from the cursor', said.splice(0), ['See the plan.', 'Dana_Lee is here']);
    select('ship'); readAloud(); await until(() => !reading); is('only the selection', said.splice(0), ['ship']);
    speak = () => {}; select('Plan'); readAloud(); is('the sentence is marked', [...CSS.highlights.get('speak')].map(String), ['Plan']); stopClaude(); is('stop', [reading, CSS.highlights.has('speak')], [null, false]);
    const map = textMap(), b = mapRange(map, map.text.indexOf('example'), map.text.indexOf('example') + 1).getBoundingClientRect();
    editor.dispatchEvent(new MouseEvent('click', { clientX: b.left + 2, clientY: b.top + 5, metaKey: true, bubbles: true })); await pause(); is('⌘-click opens the link', links, ['https://example.com/x']);
    await real({ op: 'print', ...page(), pdf: DIR + '/print.pdf' }); is('a PDF', [page().title, await real({ op: 'exists', path: DIR + '/print.pdf' })], ['Plan', true]);
  });

  await test('style check', async () => {
    await open('style.md', 'We will utilize it, and it is actually done.\n\nOne two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty and six more words are here.\n');
    const tips = () => { stylePaint(); return styleHits.map(h => h[1]); };
    prefs.style = true; is('marks', tips(), ['Simpler: use', 'Fillers', 'Passive voice', 'Long sentence: 26 words']);
    prefs.styleOff = ['Passive voice', 'Long sentences']; prefs.styleWords = 'three\n-actually'; buildStyleRe();
    is('groups off, own words', tips(), ['Simpler: use', 'Your word']);
    await open('verbs.md', 'She made a decision. We are carrying out an analysis of it, and it has an impact on us. They take a look at carry-ons.\n');
    is('hidden verbs', tips(), ['Simpler: decide', 'Simpler: analyze', 'Simpler: affect', 'Simpler: look at']);
  });

  await test('word count and headings', async () => {
    await open('words.md', '# Plan\n\nWho signs? We do.\n\n## Costs\n\nText.\n'); prefs.count = true; updateWords(serialize());
    is('details', $('#words').textContent, '9 words · 5 seconds to read · 1 question');
    select('We do.'); showWords(); is('selection', $('#words').textContent, '2 of 9 words · 5 seconds to read · 0 questions');
    openHeadings(); is('headings', [...document.querySelectorAll('#pickList button')].map(b => b.textContent), ['Plan', 'Costs']);
    document.querySelectorAll('#pickList button')[1].click(); is('go to a heading', serialize().slice(caretOffset(), caretOffset() + 8), '## Costs');
  });

  await test('proofread', async () => {
    await open('proofread.md', mail); ai = () => '[{"old":"show are","new":"show is","why":"One show"}]';
    await aiSuggest('proofread');
    is('a tracked change with a reason', [serialize().includes('show {--are--}{++is++} on'), whyOf('are', 'is')], [true, 'One show']);
    decide(changes(), false); is('reject', serialize(), mail);
    await until(() => !learning); await aiSuggest('proofread');
    is('Claude gets the rejected change', /Do not make them again:\n- you changed "[^"]*show are on/.test(asked.findLast(m => m.op === 'ai').prompt));
    decide(changes(), true); await until(() => !learning);
    ai = m => { if (m.provider === 'claude') throw new Error('usage limit'); return mail.replace('are', 'is').replace('9', '10'); };
    await aiSuggest('proofread'); is('Ollama when Claude fails', [serialize().includes('{--9--}{++10++}'), $('#status').textContent.startsWith('· Claude failed (usage limit)')], [true, true]);
  });

  await test('writing styles', async () => {
    const p = await open('styles.md', mail); ai = () => 'Hi Tom,\n\nWe need you on 10 June.\n\nSam\n'; editor.focus(); getSelection().collapse(editor, 0);
    await aiSuggest('brief');
    is('the new text shows, the file is the same', [mode, reviewEl.querySelector('.new').textContent.includes('10 June'), await disk(p)], ['rewrite', true, mail]);
    is('different facts', $('#rwFacts').textContent, 'Not in the new text: “9 June”, “3 people”. Not in the old text: “10 June”.');
    endRewrite(false); is('keep the old text', [mode, serialize()], ['write', mail]);
    await aiSuggest('brief'); endRewrite(true); is('keep the new text', serialize(), 'Hi Tom,\n\nWe need you on 10 June.\n\nSam\n');
    editUndo(); is('undo', serialize(), mail);
  });

  await test('reader check', async () => {
    await open('reader.md', mail); ai = () => '[{"quote":"9 June","note":"Which city?"}]'; openReader(); $('#readerWho').value = 'Tom';
    await readerCheck();
    is('a comment on the words', serialize(), mail.replace('9 June', '{==9 June==}{>>Claude: Which city?<<}')); is('the reader is in the request', asked.at(-1).prompt.startsWith('Reader: Tom\n'));
    editUndo(); is('undo', serialize(), mail);
  });

  await test('Ask Claude on a comment', async () => {
    const text = mail.replace('3 people', '{==3 people==}{>>Make it 4.<<}').replace('Tom', '{==Tom==}{>>Full name?<<}'), p = await open('ask.md', text), done = text.replace('{==3 people==}{>>Make it 4.<<}', '4 people');
    fake.claude = async m => { await put(p, done); return JSON.stringify({ result: 'I changed 3 to 4.\nCHANGES: [{"new":"4","why":"You asked"}]', session_id: 's1' }); };
    askComment(anchors()[1]); await until(() => asking); is('done', await until(() => !asking));
    is('only this comment is in the request', [asked.at(-1).prompt.includes('{==3 people==}{>>Make it 4.<<}'), asked.at(-1).prompt.includes('Full name')], [true, false]);
    is('review and chat', [mode, chat.session, chat.msgs.at(-1).text, chat.msgs.at(-1).meta], ['review', 's1', 'I changed 3 to 4.', '1 change to review']);
    await finishReview('a'); is('accepted', await disk(p), done);
    is('a commit before and after', (await git('log', '--format=%s', '-2', '--', 'ask.md')).trim().split('\n'), ['claude: Address this comment: Make it 4.', 'you: ask.md before edit']);
  });

  await test('another file while Claude works', async () => {
    const a = await open('busy-a.md', mail), b = await open('busy-b.md', 'Other.\n'); await openPath(a);
    let answer; ai = () => new Promise(f => answer = f);
    const run = aiSuggest('proofread'); await until(() => answer); const op = openPath(b);
    answer('[{"old":"show are","new":"show is","why":"One show"}]'); await run; await op;
    is('the change is in the first file', [(await disk(a)).includes('{--are--}{++is++}'), serialize(), await disk(b)], [true, 'Other.\n', 'Other.\n']);
  });

  await test('stop', async () => {
    await open('stop.md', mail); let fail; ai = () => new Promise((ok, no) => fail = no); fake.aiStop = () => { fail(new Error('terminated')); return true; };
    const run = aiSuggest('tighten'); await until(() => fail); stopClaude(); await run;
    is('stopped', [$('#status').textContent, serialize(), aiBusy], ['· Stopped.', mail, false]);
  });

  await test('style sheet', async () => {
    await put(`${DIR}/style-sheet.md`, '# Style sheet\n\n- Keep "touch base".\n'); await open('rules.md', mail);
    await aiSuggest('proofread'); is('the rules go with the request', asked.at(-1).system.includes('Keep "touch base".'));
    await addRule('No exclamation marks.'); is('a new rule', await disk(`${DIR}/style-sheet.md`), '# Style sheet\n\n- Keep "touch base".\n- No exclamation marks.\n');
  });

  await test('past versions', async () => {
    await open('versions.md', 'Version one.\n'); await git('add', 'versions.md'); await git('commit', '-qm', 'first');
    select('one'); type('two'); await flushSave(); await openVersions();
    is('a list of the versions', $('#pickList').textContent.endsWith('first'));
    $('#pickList button').click(); is('the differences show', await until(() => changes().length)); is('tracked changes', serialize(), 'Version {--two--}{++one++}.\n');
  });

  await test('focus', async () => {
    await open('focus.md', '# Plan\n\nThe show is on 9 June, e.g. in hall B. Dr. Lee approves it by 12 p.m. on Friday. We need three people.\n\n- posters in two sizes, i.e. A1 and A2\n');
    const bright = w => {  // the text that is not dim when the cursor is after w
      select(w, true); focusPaint(); const m = textMap(), t = m.text, rs = [...CSS.highlights.get('dim')].map(r => [mapOffset(m, r.startContainer, r.startOffset), mapOffset(m, r.endContainer, r.endOffset)]);
      return t.slice(rs.find(r => r[0] === 0)?.[1] ?? 0, rs.find(r => r[1] === t.length)?.[0] ?? t.length);
    };
    prefs.focus = 'sentence'; markPrefs();
    is('a sentence does not end after e.g., Dr., p.m. or i.e.', ['hall', 'Lee', 'Friday', 'three', 'A1'].map(bright),
      ['The show is on 9 June, e.g. in hall B. ', 'Dr. Lee approves it by 12 p.m. on Friday. ', 'Dr. Lee approves it by 12 p.m. on Friday. ', 'We need three people.', '- posters in two sizes, i.e. A1 and A2']);
    prefs.focus = 'paragraph'; markPrefs(); is('a paragraph', bright('Lee'), 'The show is on 9 June, e.g. in hall B. Dr. Lee approves it by 12 p.m. on Friday. We need three people.');
    await open('focus-long.md', Array.from({ length: 30 }, (_, i) => `Paragraph ${i + 1} has one sentence.`).join('\n\n') + '\n');
    const middle = w => { const m = textMap(), i = m.text.indexOf(w), b = mapRange(m, i, i + w.length).getBoundingClientRect(); return Math.abs(b.top + b.height / 2 - innerHeight / 2) < 15; };
    select('Paragraph 1 ', true); centerCaret(); const first = middle('Paragraph 1 ');
    select('Paragraph 30 ', true); centerCaret(); is('the first and the last line can be in the middle', [first, middle('Paragraph 30 ')], [true, true]);
    select('Paragraph 12 ', true); scrollBy(0, getSelection().getRangeAt(0).getBoundingClientRect().top - innerHeight / 4);  // the line is in the top quarter
    const before = middle('Paragraph 12 '); editor.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); editor.dispatchEvent(new MouseEvent('click', { bubbles: true }));
    is('a click puts the line in the middle', [before, await until(() => middle('Paragraph 12 '))], [false, true]);
    await new Promise(f => setTimeout(f, 500)); select('Paragraph 14', false); const y = scrollY; editor.dispatchEvent(new MouseEvent('click', { bubbles: true })); await new Promise(f => setTimeout(f, 800));
    is('but not a double click that selects words', [getSelection().toString(), scrollY], ['Paragraph 14', y]);
    select('Paragraph 20 ', true); scrollBy(0, getSelection().getRangeAt(0).getBoundingClientRect().top - innerHeight / 4);
    editor.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); editor.dispatchEvent(new MouseEvent('click', { bubbles: true }));
    $('#panelBtn').dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); await new Promise(f => setTimeout(f, 800));
    is('and not when you click in another place', middle('Paragraph 20 '), false);
    prefs.focus = ''; markPrefs();
  });

  await test('comments in a review', async () => {
    const body = 'We ship {==in spring==}{>>Which month? The price is low then.<<}. The price is {==low==}{>>Too low?<<} for us.\n\nThe team is {==small==}{>>Who?<<}.\n\nThanks.{>>Add a date.<<}\n';
    const p = await open('review-comments.md', body), claude = body.replace('low then.<<}', 'low then.<<}{>>Claude: April or May?<<}').replace('{==small==}{>>Who?<<}', 'Ana and Ben');
    await put(p, claude); await poll();
    const marks = () => [...reviewEl.querySelectorAll('.cpill')].map(m => [m.closest('del, ins')?.nodeName || '', m.textContent, m.title]);
    const items = () => [...$('#panelList').querySelectorAll('.item.open')].map(d => [...d.children].map(e => (e.className ? e.className + ': ' : '') + e.textContent));
    is('no comment text in the text', [mode, /Which|Too low|April|Who|date/.test(reviewEl.textContent)], ['review', false]);
    is('a ✱ for a comment that changed and for a comment at a point', marks(), [['INS', '✱', 'Claude: April or May?'], ['DEL', '✱', 'Who?'], ['', '✱', 'Add a date.']]);
    is('the side bar has the threads, and Claude\'s reply is new', [items(), $('#tabComments').textContent],
      [[['in spring', 'Which month? The price is low then.', 'claude new: April or May?'], ['low', 'Too low?'], ['Comment at a point', 'Add a date.']], 'Comments (3)']);
    const hl = w => [...reviewEl.querySelectorAll('.hl')].find(h => h.textContent === w), active = () => $('#panelList .item.active q')?.textContent;
    showPanel(false); hl('low').click(); is('a click on a highlight opens the thread of these words', [document.body.classList.contains('panel-open'), active()], [true, 'low']);
    await new Promise(f => setTimeout(f, 1600)); reviewEl.querySelector('ins .cpill').click(); is('a click on a ✱ opens the thread of the comment', active(), 'in spring');
    reviewEl.querySelector('ins .cpill').closest('.chg').querySelector('.x button:last-child').click();
    is('a rejected reply goes from the side bar', items()[0], ['in spring', 'Which month? The price is low then.']);
    await finishReview(null); is('Done keeps the decisions', await disk(p), body.replace('{==small==}{>>Who?<<}', 'Ana and Ben'));
  });

  await test('messages', async () => {
    await open('message.md', 'One.\n'); const e = $('#status'), over = (s, loud) => { status(s, loud); return [e.classList.contains('over'), e.scrollWidth <= e.clientWidth]; };
    is('a message that has no room in the bar goes above it', [over('Short.'), over('Long words. '.repeat(50), true), over('Short.')], [[false, true], [true, true], [false, true]]);
    status('Long words. '.repeat(50)); select('One.', true); type(' Two.'); is('it goes away when you type', [e.textContent, e.className], ['· Editing…', '']);
  });

  await test('errors', async () => {
    is('no error without a message in all tests', lost, []);
    await open('full.md', 'One.\n'); fake.write = () => { throw new Error('The disk is full.'); }; newDraft(); await pause(); delete fake.write;
    is('a command that fails shows a red message', [$('#status').textContent, $('#status').className, handle.name], ['· The disk is full.', 'loud', 'full.md']);
  });

  return bad.length ? `${bad.join('\n')}\n${bad.length} of ${count} checks failed` : `All ${count} checks passed`;
}
return Promise.race([run(), new Promise(f => setTimeout(() => f('FAILED: no result after two minutes'), 120000))]);
