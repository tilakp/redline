/* Redline's tests: test/run.sh runs this file in the Mac app. DIR is a temporary folder that is a git repo.
   "fake" answers in place of the AI models and the clipboard. All other work (files, git) is real. */
const real = native.postMessage.bind(native), asked = [];
let clip = { text: '', html: '' }, ai = () => '[]';  // what the model answers
const fake = {
  ai: m => m.system === RULES_SYSTEM ? '[]' : ai(m), aiStop: () => true, ollamaModels: () => ['test-model'],
  copy: m => { clip = { text: m.text, html: m.html }; return true; }, paste: () => clip,
};
native.postMessage = m => { if (!fake[m.op]) return real(m); asked.push(m); return Promise.resolve().then(() => fake[m.op](m)); };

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
    is('rich text becomes Markdown', htmlToMarkdown('<h2>Plan</h2><p>Text with <b>bold</b> and <a href="https://example.com">a link</a>.</p><ul><li>one</li><li>two</li></ul>'), '## Plan\n\nText with **bold** and [a link](https://example.com).\n\n- one\n- two');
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

  return bad.length ? `${bad.join('\n')}\n${bad.length} of ${count} checks failed` : `All ${count} checks passed`;
}
return Promise.race([run(), new Promise(f => setTimeout(() => f('FAILED: no result after two minutes'), 120000))]);
