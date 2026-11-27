const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');

// Where the root view measures (Android: one status bar up when translucent).
let rootBox = [0, 0, 400, 800];
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'react-native') {
    return {
      StyleSheet: { flatten: (s) => (Array.isArray(s) ? Object.assign({}, ...s) : s) },
      UIManager: { measureInWindow: (tag, cb) => setImmediate(() => cb(...rootBox)) },
      Platform: { OS: 'ios', Version: '18.0', constants: {} },
      NativeModules: {},
      Dimensions: { get: () => ({ width: 400, height: 800 }) },
    };
  }
  return originalLoad.call(this, request, parent, isMain);
};
test.after(() => { Module._load = originalLoad; });

const { captureComponentTree, withTimeout } = require('../dist/plugins/layout/layoutInspector.js');

// Minimal fibers: host views measure asynchronously like the bridge does.
function link(fiber, children) {
  fiber.child = children[0] ?? null;
  children.forEach((c, i) => { c.sibling = children[i + 1] ?? null; });
  return fiber;
}
const host = (name, box, children = [], style) => link({
  tag: 5,
  type: name,
  memoizedProps: { style },
  stateNode: { measureInWindow: (cb) => setImmediate(() => cb(...box)) },
}, children);
const component = (name, children = []) => {
  const type = function () {};
  Object.defineProperty(type, 'name', { value: name });
  return link({ tag: 0, type, memoizedProps: {} }, children);
};
const unnamed = (children) => link({ tag: 10, type: null, memoizedProps: {} }, children); // e.g. a context provider
const mount = (fiber) => {
  globalThis.__REACT_DEVTOOLS_GLOBAL_HOOK__ = {
    renderers: new Map([[1, {}]]),
    getFiberRoots: () => new Set([{
      containerInfo: 1,
      current: link({ tag: 3, type: null, memoizedProps: {} }, [fiber]),
    }]),
  };
};

test('named tree with bounds; components span their views', async () => {
  mount(component('App', [
    host('RCTView', [0, 0, 400, 800], [
      unnamed([host('RCTText', [10, 20, 100, 30])]),
      component('_Private', [host('RCTView', [10, 60, 50, 50])]),
      component('Card', [host('RCTView', [0, 200, 400, 100], [], { padding: 8 })]),
    ]),
  ]));
  const { roots: [app] } = await captureComponentTree();
  assert.equal(app.name, 'App');
  assert.deepEqual([app.x, app.y, app.w, app.h], [0, 0, 400, 800]);
  const view = app.children[0];
  assert.deepEqual(view.children.map((c) => c.name), ['RCTText', 'RCTView', 'Card']);
  const card = view.children[2];
  assert.deepEqual([card.x, card.y, card.w, card.h], [0, 200, 400, 100]);
  assert.deepEqual(card.padding, [8, 8, 8, 8]);
});

test('a fiber tree thousands of levels deep is read without overflowing', async () => {
  let fiber = host('RCTView', [0, 0, 400, 800]);
  for (let i = 0; i < 20000; i++) fiber = unnamed([fiber]);
  mount(fiber);
  const { roots } = await captureComponentTree();
  assert.deepEqual(roots.map((r) => r.name), ['RCTView']);
});

test('a view Android flattened away spans its children instead of 0×0', async () => {
  // Android answers measureInWindow for a layout-only view with no arguments.
  const flattened = link({
    tag: 5,
    type: 'RCTView',
    memoizedProps: { style: { flex: 1 } },
    stateNode: { measureInWindow: (cb) => setImmediate(() => cb()) },
  }, [host('RCTText', [10, 20, 100, 30]), host('RCTImage', [10, 60, 50, 50])]);
  mount(flattened);
  const { roots: [view] } = await captureComponentTree();
  assert.deepEqual([view.x, view.y, view.w, view.h], [10, 20, 100, 90]);
});

test('boxes are relative to the root view (Android translucent status bar)', async () => {
  rootBox = [0, -49, 400, 849]; // the root draws under a 49dp status bar
  try {
    mount(host('RCTView', [0, 0, 400, 100])); // measureInWindow: 0 = just below it
    const { roots: [view] } = await captureComponentTree();
    assert.deepEqual([view.x, view.y], [0, 49]);
  } finally {
    rootBox = [0, 0, 400, 800];
  }
});

test('props skip refs and keep long styles whole; state comes along', async () => {
  const style = Object.fromEntries(Array.from({ length: 30 }, (_, i) => [`k${i}`, i]));
  const stateHook = { memoizedState: 'loaded', queue: { dispatch() {} }, next: null };
  const refHook = { memoizedState: { current: 1 }, queue: null, next: stateHook };
  const comp = component('Profile', [host('RCTView', [0, 0, 10, 10], [], style)]);
  comp.memoizedProps = { ref: { current: {} }, userId: 7 };
  comp.memoizedState = refHook;
  mount(comp);
  const { roots: [profile] } = await captureComponentTree();
  assert.deepEqual(profile.props, { userId: '7' });
  assert.deepEqual(profile.state, { '#1': 'loaded' });
  assert.equal(profile.host, undefined);
  const view = profile.children[0];
  assert.equal(view.host, true);
  assert.deepEqual(JSON.parse(view.props.style), style); // longer than 200 chars
});

test('values JSON can\'t hold still read, and long ones come whole', async () => {
  const loop = { name: 'node' };
  loop.self = loop;
  // An Animated.Value: its children point back at it.
  const animated = { __getValue: () => 0.5, _children: [] };
  animated._children.push({ _parent: animated });
  const icon = { $$typeof: Symbol.for('react.transitional.element'), type: function Icon() {}, props: {} };
  const comp = component('Card', [host('RCTView', [0, 0, 10, 10])]);
  comp.memoizedProps = { data: loop, icon, big: 10n, failed: new TypeError('nope'), text: 'x'.repeat(1000) };
  comp.memoizedState = { memoizedState: animated, queue: { dispatch() {} }, next: null };
  mount(comp);
  const { roots: [card] } = await captureComponentTree();
  assert.equal(card.props.data, '{"name":"node","self":"[Circular]"}');
  assert.equal(card.props.icon, '<Icon />');
  assert.equal(card.props.big, '10n');
  assert.equal(card.props.failed, 'TypeError: nope');
  assert.equal(card.props.text.length, 1000); // was cut at 300
  assert.deepEqual(card.state, { '#1': 'Animated(0.5)' });
});

test('skips screens put away and says when the tree was cut', async () => {
  const screen = (activityState, box) => link({
    tag: 5,
    type: 'RNSScreen',
    memoizedProps: { activityState },
    stateNode: { measureInWindow: (cb) => setImmediate(() => cb(...box)) },
  }, [host('RCTView', box)]);
  mount(component('Stack', [screen(0, [0, 0, 400, 800]), screen(2, [0, 0, 400, 800])]));
  const { roots: [stack], truncated } = await captureComponentTree();
  assert.equal(stack.children.length, 1); // only the active screen
  assert.equal(truncated, false);

  let wide = [];
  for (let i = 0; i < 4100; i++) wide.push(host('RCTView', [0, i, 1, 1]));
  mount(component('List', wide));
  assert.equal((await captureComponentTree()).truncated, true);
});

test('says why when there is no DevTools hook', async () => {
  delete globalThis.__REACT_DEVTOOLS_GLOBAL_HOOK__;
  await assert.rejects(captureComponentTree(), /dev builds only/);
});

test('a screenshot that never comes is given up on', async () => {
  await assert.rejects(withTimeout(new Promise(() => {}), 10), /timed out/);
  assert.equal(await withTimeout(Promise.resolve('png'), 10), 'png');
});

test('a prop reaching a huge object graph doesn\'t freeze the app', async () => {
  // Shared all the way down: written out whole it's 2^40 objects, like a
  // ref into the fiber tree (return / child / alternate everywhere).
  let graph = { leaf: 1 };
  for (let i = 0; i < 40; i++) graph = { a: graph, b: graph };
  const ref = { current: { _nativeTag: 12, _children: [], viewConfig: {} } };
  const comp = component('Screen', [host('RCTView', [0, 0, 10, 10])]);
  comp.memoizedProps = { graph, listRef: ref };
  mount(comp);
  const started = Date.now();
  const { roots: [screen] } = await captureComponentTree();
  assert.ok(Date.now() - started < 1000, `took ${Date.now() - started} ms`);
  assert.ok(screen.props.graph.length <= 4001);
  assert.ok(screen.props.graph.endsWith('…'));
  assert.equal(screen.props.listRef, '{"current":"[NativeView]"}');
});

test('a password field\'s text never shows: not in its props, not in a parent\'s state', async () => {
  // RN keeps what was typed in a ref (lastNativeTextRef); the screen keeps it in useState.
  const input = component('TextInput', [host('RCTSinglelineTextInputView', [0, 0, 100, 40])]);
  input.memoizedProps = { secureTextEntry: true, value: 'hunter2', placeholder: 'Password' };
  input.memoizedState = { memoizedState: { current: 'hunter2' }, queue: null, next: null };
  input.child.memoizedProps = { secureTextEntry: true, text: 'hunter2' };
  const login = component('Login', [input]);
  const userHook = { memoizedState: { password: 'hunter2', user: 'ada' }, queue: { dispatch() {} }, next: null };
  login.memoizedState = { memoizedState: 'hunter2', queue: { dispatch() {} }, next: userHook };
  mount(login);
  const { roots: [screen] } = await captureComponentTree();
  assert.equal(JSON.stringify(screen).includes('hunter2'), false);
  assert.deepEqual(screen.state, { '#1': '••••', '#2': '{"password":"••••","user":"ada"}' });
  assert.deepEqual(screen.children[0].props, { secureTextEntry: 'true', value: '••••', placeholder: 'Password' });
});

test('New Architecture: the root\'s origin comes from its first view, never UIManager.measureInWindow', async () => {
  global.RN$Bridgeless = true;
  rootBox = [0, -49, 400, 849]; // what the (stubbed-out) UIManager would answer: it must not be asked
  try {
    mount(component('App', [host('RCTView', [0, 24, 400, 776], [host('RCTText', [10, 34, 100, 30])])]));
    const { roots: [app] } = await captureComponentTree();
    assert.deepEqual([app.x, app.y], [0, 0]);
    const text = app.children[0].children[0];
    assert.deepEqual([text.x, text.y], [10, 10]);
  } finally {
    delete global.RN$Bridgeless;
    rootBox = [0, 0, 400, 800];
  }
});
