const assert = require('node:assert/strict');

class FakeClassList {
  set = new Set();
  add(name) {
    this.set.add(name);
  }
  remove(name) {
    this.set.delete(name);
  }
  toggle(name, force) {
    assert.notEqual(force, undefined, 'the double takes toggle() with force only');
    if (force) this.set.add(name);
    else this.set.delete(name);
  }
  contains(name) {
    return this.set.has(name);
  }
}

class FakeElement {
  children = [];
  dataset = {};
  style = { setProperty() {} };
  classList = new FakeClassList();
  listeners = new Map();
  attributes = new Map();
  textContent = '';
  value = '';
  placeholder = '';
  scrollTop = 0;
  focused = false;

  set className(val) {
    this.classList.set = new Set(val.split(/\s+/).filter(Boolean));
  }
  setAttribute(name, value) {
    this.attributes.set(name, String(value));
  }
  getAttribute(name) {
    return this.attributes.get(name) ?? null;
  }
  removeAttribute(name) {
    this.attributes.delete(name);
  }
  append(...nodes) {
    this.children.push(...nodes);
  }
  replaceChildren(...nodes) {
    this.children = nodes;
  }
  addEventListener(type, fn) {
    if (!this.listeners.has(type)) this.listeners.set(type, []);
    this.listeners.get(type).push(fn);
  }
  dispatch(type, event = {}) {
    let prevented = false;
    const ev = {
      ...event,
      target: event.target || this,
      preventDefault() {
        prevented = true;
      },
    };
    for (const fn of this.listeners.get(type) || []) {
      fn(ev);
    }
    return prevented;
  }
  querySelectorAll(selector) {
    assert(selector.startsWith('.'), `unsupported selector: ${selector}`);
    const cls = selector.slice(1);
    const out = [];
    const walk = (el) => {
      for (const child of el.children) {
        if (child.classList.contains(cls)) out.push(child);
        walk(child);
      }
    };
    walk(this);
    return out;
  }
  getBoundingClientRect() {
    return { width: this.textContent.length * 8 };
  }
  scrollIntoView() {}
  focus() {
    this.focused = true;
  }
  blur() {
    this.focused = false;
  }
}

module.exports = { FakeElement };
