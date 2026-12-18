const SAFE_KEY = /^[a-zA-Z_]\w*$/;
const RESERVED_KEYS = new Set(["__proto__", "constructor", "prototype"]);
const FLOAT_TAG = "$live_lift_float";
const KEY_ATTR = "data-live-lift-key";
const NODE_ID_ATTR = "data-live-lift-node-id";
const decodedEntities = new WeakMap();
const reloadingViews = new WeakSet();
const hasOwn = Object.hasOwn;
const isArray = Array.isArray;
const isSafeInt = Number.isSafeInteger;
const keysOf = Object.keys;

function err(message) {
  throw new Error(message);
}

function isFalsy(value) {
  return value === false || value === null;
}

function isObject(value) {
  return Boolean(value && typeof value === "object" && !isArray(value));
}

function isUnsafeKey(key, extra) {
  return !SAFE_KEY.test(key) || RESERVED_KEYS.has(key) || key === extra;
}

function utf8Length(value) {
  let bytes = value.length;
  for (let i = 0; i < value.length; i += 1) {
    const c = value.charCodeAt(i);
    if (c > 127) {
      if (c < 2048) bytes += 1;
      else if (c < 55296 || c > 57343 || (c < 56320 && value.charCodeAt(++i) >= 56320 && value.charCodeAt(i) <= 57343)) bytes += 2;
      else err("Invalid LiveLift Unicode");
    }
  }
  return bytes;
}

function assertSequence(value, name) {
  if (!isSafeInt(value) || value < 0) err(`Invalid LiveLift ${name}`);
}

// The attribute is a snapshot, not a queue. LiveView may strip client data-* on a patch.
function islandStatus(hook, status) {
  const ds = hook.el.dataset;
  if (ds.liveLiftStatus !== status) ds.liveLiftStatus = status;
  if (hook.islandStatus === status) return;
  hook.islandStatus = status;
  // Notify after the transaction, never re-entering an action before it was sent.
  if (hook.noticeQueued || !hook.el.dispatchEvent) return;
  hook.noticeQueued = true;
  queueMicrotask(() => {
    hook.noticeQueued = false;
    const current = hook.islandStatus;
    if (!current || current === hook.lastNotice) return;
    hook.lastNotice = current;
    hook.el.dispatchEvent(new CustomEvent("live-lift:status", {bubbles: true, detail: current}));
  });
}

// This is a notice, never a request to retry. A previous instance might have committed.
function interrupted(hook, reason) {
  if (hook.el.dispatchEvent) queueMicrotask(() => {
    if (hook.islandStatus) hook.el.dispatchEvent(new CustomEvent("live-lift:interrupted", {bubbles: true, detail: reason}));
  });
}

function showStatus(element, message) {
  const status = element.ownerDocument?.createElement("output");
  if (status) {
    status.textContent = message;
    element.append(status);
  }
}

function decodeEntities(node, attribute) {
  if (!/[&\r<]/.test(node.value)) return node.value;
  if (!decodedEntities.has(node)) {
    const decoder = document.createElement("i");
    // Parse compile-time literals in their HTML context. Escape quotes to keep
    // an attribute literal inside the wrapper's attribute.
    decoder.innerHTML = attribute ? `<a id="${node.value.replace(/"/g, "&quot;")}">` : node.value;
    decodedEntities.set(node, attribute ? decoder.firstChild.id : decoder.textContent);
  }
  return decodedEntities.get(node);
}

function isFloat(value) {
  return isObject(value) && hasOwn(value, FLOAT_TAG) && keysOf(value).length === 1;
}

function isCanonicalFloat(text) {
  const value = Number(text);
  if (!Number.isFinite(value)) return false;
  if (Object.is(value, -0)) return text === "-0.0";

  const [mantissa, exponent] = value.toExponential().split("e");
  const decimal = (digits) => digits.includes(".") ? digits : digits + ".0";
  const scientific = `${decimal(mantissa)}e${Number(exponent)}`;
  // Elixir uses scientific notation beyond the safe integer range and for very small values.
  if (Math.abs(value) >= 2 ** 53 || exponent <= -5) return text === scientific;

  const fixed = decimal(String(value));
  return text === (scientific.length < fixed.length ? scientific : fixed);
}

function validateState(state) {
  if (!isObject(state) || isFloat(state)) err("LiveLift state must be a map");
  const path = [];
  let nodes = 0;
  let bytes = 0;

  function fail(message, suffix = "") {
    let out = "state";
    for (const part of path) out += typeof part === "number" ? `[${part}]` : `.${part}`;
    err(`${message} at ${out}${suffix}`);
  }

  function charge(n, b) {
    if ((nodes += n) > 50_000 /* MAX_STATE_NODES */ || (bytes += b) > 1_048_576 /* MAX_STATE_BYTES */) {
      fail("LiveLift state size limit exceeded");
    }
  }

  function walk(value, depth) {
    if (typeof value === "string") return charge(1, utf8Length(value));
    if (typeof value === "boolean" || value === null || isSafeInt(value)) return charge(1, 0);
    if (isArray(value)) {
      if (depth < 16) {
        if (value.length > 10_000 /* MAX_LIST_LENGTH */) fail("LiveLift list length limit exceeded");
        charge(1, 0);
        for (let i = 0; i < value.length; i += 1) {
          path.push(i);
          walk(value[i], depth + 1);
          path.pop();
        }
        return;
      }
    } else if (value && typeof value === "object" && Object.getPrototypeOf(value) === Object.prototype) {
      const keys = keysOf(value);
      if (keys.length === 1 && keys[0] === FLOAT_TAG) {
        const text = value[FLOAT_TAG];
        if (typeof text !== "string" || !isCanonicalFloat(text)) fail("Invalid LiveLift float");
        return charge(1, text.length + 16);
      }
      if (depth < 16) {
        if (keys.length > 1_024 /* MAX_MAP_FIELDS */) fail("LiveLift map field limit exceeded");
        charge(1, 0);
        for (const key of keys) {
          if (isUnsafeKey(key)) fail("Unsafe LiveLift state key", `: ${key}`);
          charge(0, key.length);
          path.push(key);
          walk(value[key], depth + 1);
          path.pop();
        }
        return;
      }
    }
    fail("Unsupported LiveLift state value");
  }

  walk(state, 0);
}

function sameValue(left, right) {
  if (Object.is(left, right)) return true;
  if (!left || !right || typeof left !== "object" || typeof right !== "object") return false;
  if (isArray(left) !== isArray(right)) return false;
  if (isArray(left)) {
    return left.length === right.length && left.every((item, index) => sameValue(item, right[index]));
  }
  const keys = keysOf(left);
  return keys.length === keysOf(right).length &&
    keys.every((key) => hasOwn(right, key) && sameValue(left[key], right[key]));
}

function evaluate(expr, scope) {
  if (expr.type === "literal") return expr.value;
  if (expr.type === "float") return {[FLOAT_TAG]: expr.value};
  if (expr.type === "map") {
    return Object.fromEntries(expr.entries.map(({key, expr: value}) => [key, evaluate(value, scope)]));
  }
  if (expr.type === "list") return expr.items.map((item) => evaluate(item, scope));
  if (expr.type === "and") {
    const left = evaluate(expr.left, scope);
    return isFalsy(left) ? left : evaluate(expr.right, scope);
  }
  if (expr.type === "path") return readPath(expr, scope);
  err(`Unsupported client expression: ${expr.type}`);
}

const MISSING_PATH = Symbol();

function readPath(expr, scope, allowMissing = false) {
  let value;
  let offset = 0;
  const {root, fields} = expr;
  if (root === "state" && fields.length && hasOwn(scope, fields[0])) {
    value = scope[fields[offset++]];
  } else {
    if (!hasOwn(scope, root)) {
      if (allowMissing) return MISSING_PATH;
      err(`Missing client scope: ${root}`);
    }
    value = scope[root];
  }
  for (; offset < fields.length; offset += 1) {
    const field = fields[offset];
    if (!value || typeof value !== "object" || !hasOwn(value, field)) {
      if (allowMissing) return MISSING_PATH;
      err(`Missing client field: ${field}`);
    }
    value = value[field];
  }
  return value;
}

function display(value) {
  if (value === null) return "";
  const type = typeof value;
  if (type === "string") return value;
  if (type === "number" || type === "boolean") return String(value);
  if (isFloat(value)) return value[FLOAT_TAG];
  err("Cannot display a client collection directly");
}

function classValue(value) {
  if (isArray(value)) return classTokens(value).join(" ");
  return value === false ? "" : display(value);
}

function classTokens(value) {
  return value.flatMap((item) => {
    if (isFalsy(item)) return [];
    return isArray(item) ? classTokens(item) : [display(item)];
  });
}

function nativeClassValue(expr, value) {
  if (!isArray(value) || expr.type !== "list") return classValue(value);
  const prefixCount = expr.items.findIndex((item) => item.type !== "literal" || typeof item.value !== "string");
  if (prefixCount > 0) {
    // HEEx inlines a literal class prefix and retains its separator even when the dynamic tail is empty.
    return `${classValue(value.slice(0, prefixCount))} ${classValue(value.slice(prefixCount))}`;
  }
  return classValue(value);
}

function pathLabel(expr) {
  if (expr.type !== "path") return "expression";
  return (expr.root === "state" ? expr.fields : [expr.root, ...expr.fields]).join(".");
}

function serializeForm(form, _target, entries = new FormData(form)) {
  const params = Object.create(null);
  for (const [name, value] of entries) {
    if (typeof value !== "string") err(`Unsupported form value: ${name}`);
    if (!/^[a-zA-Z_]\w*(\[[a-zA-Z_]\w*\]){0,3}$/.test(name)) {
      err(`Unsupported form name: ${name}`);
    }
    const path = name.match(/[a-zA-Z_]\w*/g);
    let current = params;
    path.forEach((key, index) => {
      if (RESERVED_KEYS.has(key) || key === "_live_lift_seq") err(`Unsafe form name: ${name}`);
      if (index === path.length - 1) {
        if (hasOwn(current, key)) err(`Duplicate form parameter: ${name}`);
        current[key] = value;
      } else {
        current = current[key] ??= Object.create(null);
        if (typeof current !== "object") err(`Conflicting form parameter: ${name}`);
      }
    });
  }
  return params;
}

function validateEventParams(params, depth = 0, budget = {fields: 0, bytes: 0}) {
  if (!isObject(params)) err("LiveLift event params must be a map");
  const keys = keysOf(params);
  if (depth && !keys.length) err("Unsupported empty LiveLift event parameter map");
  for (const key of keys) {
    if (isUnsafeKey(key, "_live_lift_seq")) err(`Unsafe LiveLift event parameter: ${key}`);
    const value = params[key];
    budget.bytes += key.length;
    if (typeof value === "string") {
      budget.fields += 1;
      budget.bytes += utf8Length(value);
    } else if (isObject(value) && depth < 3) {
      validateEventParams(value, depth + 1, budget);
    } else {
      err(`Unsupported LiveLift event parameter: ${key}`);
    }
    if (budget.fields > 64 /* MAX_EVENT_FIELDS */) err("LiveLift event parameter limit exceeded");
    if (budget.bytes > 65_536 /* MAX_EVENT_BYTES */) err("LiveLift event parameter size limit exceeded");
  }
}

const dependencyPlans = new WeakMap();
const renderedTemplates = new WeakMap();
const hydratedElements = new WeakSet();
const renderTargets = new WeakMap();
const IN_ROW = Symbol();
const NATIVE_TEXT = Symbol();

function dependencyPlan(root) {
  if (dependencyPlans.has(root)) return dependencyPlans.get(root);
  const variable = root.for?.var;
  const state = new Map();
  const item = new Map();

  function expression(expr) {
    if (!expr || expr.type === "literal" || expr.type === "float") return true;
    if (expr.type === "path") {
      const local = variable !== undefined &&
        (expr.root === variable || (expr.root === "state" && expr.fields[0] === variable));
      if (!local && expr.root !== "state") return false;
      (local ? item : state).set(JSON.stringify([expr.root, expr.fields]), expr);
      return true;
    }
    if (expr.type === "map") return expr.entries.every((entry) => expression(entry.expr));
    if (expr.type === "list") return expr.items.every(expression);
    if (expr.type === "and") return expression(expr.left) && expression(expr.right);
    return false;
  }

  function subtree(node) {
    if (node.type === "text") return true;
    if (node.type === "binding") return expression(node.expr);
    if (node.type === "component") return variable !== undefined &&
      node.props.every((prop) => expression(prop.expr));
    if (node.type !== "element" || (node !== root && node.for)) return false;
    // Unkeyed form controls still reconcile their live values and selection.
    if (variable === undefined && ["form", "input", "select", "textarea", "option"].includes(node.tag)) return false;
    return expression(node.if) && expression(node.key) && node.attrs.every((attr) => {
      if (attr.name === "data-live-lift-show") {
        return expression({type: "path", root: "state", fields: [attr.value]});
      }
      return !["dynamic", "native_dynamic", "params", "boolean"].includes(attr.type) ||
        expression(attr.value);
    }) && node.children.every(subtree);
  }

  const plan = subtree(root) ? {state: [...state.values()], item: [...item.values()]} : null;
  dependencyPlans.set(root, plan);
  return plan;
}

function samePaths(paths, previous, current) {
  return paths.every((path) => sameValue(readPath(path, previous, true), readPath(path, current, true)));
}

function elementName(node) {
  return node.name ?? node.tag.toLowerCase();
}

function rowKey(node, scope, keys) {
  const key = evaluate(node.key, scope);
  if (typeof key !== "string" && !isSafeInt(key)) err(":key must be a string or safe integer");
  const keyString = String(key);
  if (keys.has(keyString)) err(`Duplicate client list key: ${key}`);
  keys.add(keyString);
  return keyString;
}

function isHidden(node, scope) {
  return Boolean(node.if && isFalsy(evaluate(node.if, scope)));
}

function hydrateElements(nodes, scope, parent) {
  let child = parent.firstElementChild;

  function hydrate(node, itemScope, key) {
    if (isHidden(node, itemScope)) return;
    const name = elementName(node);
    // A browser wraps direct table rows in an implicit tbody.
    if (name === "tr" && parent.localName === "table" && child?.localName === "tbody") {
      child = child.firstElementChild;
    }
    if (child?.localName !== name) return;
    const element = child;
    child = element.nextElementSibling;
    if (!child && element.parentNode !== parent) child = element.parentNode.nextElementSibling;

    if (key !== null) {
      if (element.id !== key) return;
      element.setAttribute(KEY_ATTR, key);
    }
    if (node.if || key !== null) element.setAttribute(NODE_ID_ATTR, node.node_id);
    renderedTemplates.set(element, node);
    hydratedElements.add(element);
    hydrateElements(node.children, itemScope, element);
  }

  for (const node of nodes) {
    if (node.type !== "element") continue;
    if (node.for) {
      const items = evaluate(node.for.source, scope);
      if (!isArray(items)) err(":for expects a list");
      const keys = new Set();
      for (const item of items) {
        const itemScope = {...scope, [node.for.var]: item};
        hydrate(node, itemScope, rowKey(node, itemScope, keys));
      }
    } else {
      hydrate(node, scope, null);
    }
  }
}

function renderNodes(nodes, scope, views, stack = [], textOnly = false, parent = null,
  deferredText = null, textRun = scope[NATIVE_TEXT] && !deferredText ? {previousCR: false} : null) {
  let previous;
  if (parent && scope.__previousState && nodes.some((node) => node.type === "element" && !node.for)) {
    previous = new Map();
    for (const child of parent.children) {
      const template = renderedTemplates.get(child);
      if (template && !template.for) previous.set(template, child);
    }
  }
  // HEEx renders adjacent bindings without the hook's synthetic comments.
  return nodes.flatMap((node) => {
    const children = renderNode(node, scope, views, stack, textOnly, previous, deferredText, textRun, parent);
    if (textRun?.previousCR && node.type === "element" && children.length) textRun.previousCR = false;
    return children;
  });
}

function normalizeLineEndings(value) {
  return value.replace(/\r\n?/g, "\n");
}

function joinLineEnding(source, value, textRun) {
  if (!textRun || !source) return value;
  const joinsPrevious = textRun.previousCR && source.startsWith("\n");
  textRun.previousCR = source.endsWith("\r");
  return joinsPrevious ? value.slice(1) : value;
}

function reuseMarker(element) {
  // Keep live children attached until their parent reconciles them.
  const marker = document.createComment("");
  marker.__liveLiftReuse = element;
  return marker;
}

function renderNode(node, scope, views, stack, textOnly, previousChildren, deferredText, textRun, parent) {
  if (node.type === "text") {
    return [document.createTextNode(joinLineEnding(node.value, decodeEntities(node), textRun))];
  }
  if (node.type === "binding") {
    const value = display(evaluate(node.expr, scope));
    const normalized = deferredText ? value : joinLineEnding(value, normalizeLineEndings(value), textRun);
    const text = document.createTextNode(normalized);
    deferredText?.push(text);
    if (textOnly) return [text];
    return [document.createComment("live-lift:text"), text, document.createComment("live-lift:end")];
  }
  if (node.type === "component") {
    if (stack.includes(node.module)) err(`Recursive LiveLift client component: ${node.module}`);
    const component = views[node.module];
    if (!component || component.component !== true) err(`Unknown LiveLift client component: ${node.module}`);
    const props = Object.fromEntries(node.props.map((prop) => [prop.name, evaluate(prop.expr, scope)]));
    validateState(props);
    return renderNodes(component.template, {state: props, [NATIVE_TEXT]: scope[NATIVE_TEXT]},
      views, [...stack, node.module],
      false, null, null, textRun);
  }
  if (node.type !== "element") err(`Unsupported client node: ${node.type}`);

  if (node.for) {
    const items = evaluate(node.for.source, scope);
    if (!isArray(items)) err(":for expects a list");
    // Each row consumes the loop scope synchronously.
    const loopVar = node.for.var;
    const itemScope = {...scope, [loopVar]: null, [IN_ROW]: true};
    const keys = new Set();
    const plan = scope[IN_ROW] ? null : dependencyPlan(node);
    const previousScope = {state: scope.__previousState};
    const prevItemScope = {...previousScope, [loopVar]: null};
    const previous = new Map();
    const existing = new Map();
    if (plan && scope.__previousState && parent &&
        node.for.source.type === "path" && node.for.source.root === "state" &&
        samePaths(plan.state, previousScope, scope)) {
      const oldItems = readPath(node.for.source, previousScope, true);
      if (isArray(oldItems)) {
        for (const oldItem of oldItems) {
          prevItemScope[loopVar] = oldItem;
          previous.set(String(evaluate(node.key, prevItemScope)), oldItem);
        }
      }
      const name = elementName(node);
      const collect = (list) => {
        for (const element of list) {
          if (name === "tr" && parent.localName === "table" && element.localName === "tbody") {
            collect(element.children);
            continue;
          }
          const key = element.getAttribute(KEY_ATTR);
          if (key !== null && element.localName === name &&
              element.getAttribute(NODE_ID_ATTR) === node.node_id) {
            existing.set(key, element);
          }
        }
      };
      collect(parent.children);
    }
    const out = [];
    for (const item of items) {
      itemScope[loopVar] = item;
      const keyString = rowKey(node, itemScope, keys);
      const priorItem = previous.get(keyString);
      const reused = existing.get(keyString);
      if (reused && previous.has(keyString) &&
          (Object.is(priorItem, item) || (prevItemScope[loopVar] = priorItem, samePaths(plan.item, prevItemScope, itemScope)))) {
        out.push(reuseMarker(reused));
      } else {
        const el = renderElement(node, itemScope, keyString, views, stack);
        if (el) out.push(el);
      }
    }
    return out;
  }
  const current = previousChildren?.get(node);
  const plan = current && !hydratedElements.has(current) && dependencyPlan(node);
  if (plan && samePaths(plan.state, {state: scope.__previousState}, scope)) return [reuseMarker(current)];
  const el = renderElement(node, scope, null, views, stack, current);
  return el ? [el] : [];
}

function renderElement(node, scope, key, views, stack, current) {
  if (isHidden(node, scope)) return null;
  const element = node.create?.() ?? document.createElement(node.tag);
  for (const attr of node.attrs) {
    if (attr.name === "data-live-lift-show") {
      element.setAttribute(attr.name, attr.value);
      element.hidden = isFalsy(evaluate({type: "path", root: "state", fields: [attr.value]}, scope));
    } else if (attr.type === "dynamic") {
      element.setAttribute(attr.name, normalizeLineEndings(display(evaluate(attr.value, scope))));
      element.setAttribute(`data-live-lift-bind-${attr.name}`, pathLabel(attr.value));
    } else if (attr.type === "native_dynamic") {
      const value = evaluate(attr.value, scope);
      if (attr.name !== "class" && isArray(value)) err(`${attr.name} requires a scalar value`);
      const rendered = attr.name === "class" ? nativeClassValue(attr.value, value) : isFalsy(value) ? null : display(value);
      if (rendered !== null) {
        element.setAttribute(attr.name, rendered === "true" && value === true ? "" : normalizeLineEndings(rendered));
      }
    } else if (attr.type === "params") {
      element.setAttribute("data-live-lift-params", JSON.stringify(evaluate(attr.value, scope)));
    } else if (attr.type === "boolean") {
      const value = evaluate(attr.value, scope);
      if (value !== true && !isFalsy(value)) err(`${attr.name} requires a boolean or null`);
      element.toggleAttribute(attr.name, value === true);
      element[attr.name] = value === true;
    } else {
      element.setAttribute(attr.name, decodeEntities(attr, true));
    }
  }
  if (key !== null) element.setAttribute(KEY_ATTR, key);
  if (node.node_id !== null) element.setAttribute(NODE_ID_ATTR, node.node_id);
  renderedTemplates.set(element, node);
  if (current) renderTargets.set(element, current);
  // Give generated formatters the original text so they can join CRLF across nodes.
  const deferredText = node.format ? [] : null;
  element.append(...renderNodes(node.children, scope, views, stack, node.tag === "textarea", current, deferredText));
  if (deferredText) {
    node.format(element);
    for (const text of deferredText) text.data = normalizeLineEndings(text.data);
  }
  return element;
}

function reconcile(parent, desired) {
  if (!parent.firstChild) return parent.append(...desired);
  const previous = [...parent.childNodes];
  const used = new Set();
  const matched = new Map();
  const unmarked = [];
  const nodeKey = (node) => {
    if (node.nodeType !== 1) return null;
    const key = node.getAttribute(KEY_ATTR);
    const id = node.getAttribute(NODE_ID_ATTR);
    return key !== null ? `k:${node.tagName}:${id}:${key}` : id !== null ? `i:${node.tagName}:${id}` : null;
  };
  for (const node of previous) {
    const key = nodeKey(node);
    if (key) matched.set(key, node);
    else unmarked.push(node);
  }
  let cursor = parent.firstChild;
  const checkParent = (node, kind) => {
    if (node.parentNode !== parent || used.has(node)) err(`LiveLift ${kind} changed parent before reconciliation`);
  };
  for (let index = 0; index < desired.length; index += 1) {
    const next = desired[index];
    let chosen = next.__liveLiftReuse;
    if (chosen) {
      checkParent(chosen, "node");
    } else {
      let current = renderTargets.get(next);
      if (current) checkParent(current, "subtree");
      if (!current) {
        const key = nodeKey(next);
        if (key) current = matched.get(key);
        else {
          const template = renderedTemplates.get(next);
          const matchesUnmarked = (node) => node && !used.has(node) && node.nodeType === next.nodeType &&
            (node.nodeType !== 1 || (!nodeKey(node) && node.tagName === next.tagName &&
              (!renderedTemplates.has(node) || renderedTemplates.get(node) === template)));
          current = matchesUnmarked(previous[index]) ? previous[index] : unmarked.find(matchesUnmarked);
        }
      }
      if (current) patchNode(current, next);
      chosen = current || next;
    }
    used.add(chosen);
    if (cursor !== chosen) parent.insertBefore(chosen, cursor);
    cursor = chosen.nextSibling;
  }
  for (const node of previous) if (!used.has(node)) node.remove();
}

function patchNode(current, next) {
  if (current.nodeType !== 1) {
    if (current.nodeValue !== next.nodeValue) current.nodeValue = next.nodeValue;
    return;
  }
  renderedTemplates.set(current, renderedTemplates.get(next));
  hydratedElements.delete(current);
  current.__liveLiftPatch?.(next);
  const tag = current.localName;
  const hadValueAttribute = current.hasAttribute("value");
  const inputDefaultChanged = tag === "input" && current.defaultValue !== next.defaultValue;
  for (let i = current.attributes.length - 1; i >= 0; i -= 1) {
    const name = current.attributes[i].name;
    // The component CID belongs to LiveView and is supplied by its original ~H render.
    if (name !== "phx-target" && !next.hasAttribute(name)) current.removeAttribute(name);
  }
  for (const attr of next.attributes) {
    if (current.getAttribute(attr.name) !== attr.value) current.setAttributeNode(attr.cloneNode());
  }
  if (tag === "input") {
    if (next.hasAttribute("value")) {
      if ((!next.hasAttribute("phx-debounce") || inputDefaultChanged) && current.value !== next.value) {
        current.value = next.value;
      }
    } else if (hadValueAttribute) {
      current.value = "";
    }
    if (current.checked !== next.checked) current.checked = next.checked;
  }
  if (tag === "option" && current.selected !== next.selected) current.selected = next.selected;
  if (current.hidden !== next.hidden) current.hidden = next.hidden;
  // Reconcile the text nodes without replacing an edit when the rendered default stays the same.
  const updateValue = tag === "textarea" && current.defaultValue !== next.defaultValue;
  if (current.firstChild || next.firstChild) reconcile(current, [...next.childNodes]);
  next.__liveLiftAfterPatch?.(current);
  if (updateValue && current.value !== next.value) {
    current.value = next.value;
  }
}

function frameBatch(apply) {
  let pending = null;
  let frame = null;
  let timer = null;

  function clear() {
    if (frame !== null) cancelAnimationFrame(frame);
    if (timer !== null) clearTimeout(timer);
    pending = frame = timer = null;
  }

  function flush() {
    const snapshot = pending;
    clear();
    if (snapshot) apply(snapshot);
  }

  function enqueue(snapshot) {
    if (typeof requestAnimationFrame !== "function") {
      apply(snapshot);
      return;
    }
    if (pending && (pending.revision > snapshot.revision ||
        (pending.revision === snapshot.revision && pending.ack_seq > snapshot.ack_seq))) return;
    pending = snapshot;
    if (frame !== null) return;
    frame = requestAnimationFrame(flush);
    // Hidden documents can stop producing animation frames.
    timer = setTimeout(flush, 48);
  }

  return {enqueue, flush, clear};
}

function replay(actions, state, pending, timers) {
  if (timers) return timers.replay(actions, state, pending, replay);
  for (const {action, eventData} of pending) {
    state = actions[action](state, eventData);
    validateState(state);
  }
  return state;
}

/**
 * Runs user-defined client actions in a LiveView-owned page.
 * The app supplies its own HEEx and marks only the locally owned DOM subtree.
 */
export function createClientHook(views) {
  const imports = new WeakMap();

  return {
    mounted() {
      const ds = this.el.dataset;
      const name = ds.liveLiftModule;
      const entry = hasOwn(views, name) ? views[name] : undefined;
      const fallback = () => islandStatus(this, ds.liveLiftMode === "component" ? "server-only" : "unavailable");
      if (!entry) {
        this.loading = {};
        fallback();
        err(`Unknown LiveLift view: ${name}`);
      }
      const mount = (...args) => {
        try {
          this.mountView(...args);
          islandStatus(this, "online");
        } catch (error) {
          // Keep subsequent lifecycle callbacks off a partially mounted island.
          this.loading ??= {};
          fallback();
          // Extensions can acquire listeners or observers before the first render.
          this.cleanups?.splice(0).forEach(cleanup => cleanup());
          throw error;
        }
      };
      if (typeof entry !== "function") {
        mount(entry, views);
        return;
      }

      const loading = {snapshot: ds.liveLiftState, disconnected: false};
      this.loading = loading;
      ds.liveLiftLoad = "loading";
      islandStatus(this, "loading");
      if (!imports.has(entry)) {
        imports.set(entry, Promise.resolve().then(entry).catch((error) => {
          imports.delete(entry);
          throw error;
        }));
      }
      return imports.get(entry).then(({views: loaded}) => {
        if (this.loading !== loading) return;
        if (!loaded || !hasOwn(loaded, name)) err(`Unknown LiveLift view: ${name}`);
        mount(loaded[name], loaded, loading.snapshot);
        this.loading = null;
        if (loading.disconnected) this.disconnected();
        ds.liveLiftLoad = "ready";
      }).catch(() => {
        if (this.loading !== loading) return;
        ds.liveLiftLoad = "error";
        fallback();
        showStatus(this.el, "Local updates could not load. Reload.");
        const error = new Error("LiveLift view failed to load");
        if (typeof reportError === "function") reportError(error);
        else console.error(error);
      });
    },

    mountView(view, views, snapshot = this.el.dataset.liveLiftState) {
      const el = this.el;
      const ds = el.dataset;
      this.cleanups = [];
      el.__liveLiftCleanup = (cleanup) => this.cleanups.push(cleanup);
      let formParams;
      try {
        formParams = view.prepare?.(el, serializeForm) ?? serializeForm;
      } finally {
        delete el.__liveLiftCleanup;
      }
      this.view = view;
      this.viewRegistry = views;
      const currentSnapshot = ds.liveLiftState;
      const refresh = snapshot !== currentSnapshot;
      this.state = JSON.parse(currentSnapshot);
      validateState(this.state);
      const serverRendered = el.hasChildNodes();
      const serverFields = this.serverFields = new Set(JSON.parse(ds.liveLiftServerFields || "[]"));
      for (const field of serverFields) {
        if (!hasOwn(this.state, field)) err(`Missing server-owned field: ${field}`);
      }
      this.serverRevision = Number(ds.liveLiftServerRevision || "0");
      assertSequence(this.serverRevision, "server revision");
      const optimistic = this.optimistic = ds.liveLiftMode === "component";
      if (serverRendered && optimistic) {
        // LiveView may update the dataset while a lazy import leaves the SSR children intact.
        const state = refresh ? JSON.parse(snapshot) : this.state;
        if (refresh) validateState(state);
        hydrateElements(view.template, {state}, el);
      }
      // Key by the actual control: keyed reorders preserve it; replacement starts a new edit.
      const lastTextValues = new WeakMap();
      const debouncedChanges = new Map();
      let recoveryBlocked = false;
      const reportSync = () => islandStatus(this, recoveryBlocked ? "blocked" :
        this.offline ? "offline" : this.pending.length ? "pending" : "online");
      let disposed = false;
      const liveRoot = optimistic && el.closest?.("[data-phx-session]");
      if (optimistic) {
        this.connectionEpoch ??= 0;
        this.cleanups.push(() => {
          disposed = true;
          this.connectionEpoch += 1; // invalidate ordinary in-flight replies
          this.authoritativeBatch?.clear();
          this.timers?.clear();
          for (const entry of debouncedChanges.values()) clearTimeout(entry.timer);
          debouncedChanges.clear();
        });
        this.authoritativeState = this.state;
        this.pending = [];
        this.recovery = null;
        this.instance = ds.liveLiftInstance;
        this.ackSequence = Number(ds.liveLiftAckSeq || "0");
        this.nextSequence = this.ackSequence + 1;
        if (!isSafeInt(this.nextSequence) || this.nextSequence < 1) {
          err("Invalid LiveLift event sequence");
        }
        this.reconnectPending = false;
        this.offline = false;
        this.offlineQueue = [];
        this.timers = view.timers?.(this, validateState);
        this.authoritativeBatch = frameBatch(({revision, state, ack_seq, timers}) => {
          this.applyAuthoritative(revision, state, ack_seq, timers);
          this.recoverPending();
        });
        this.resetOptimisticSnapshot = () => {
          const instance = ds.liveLiftInstance;
          const sameInstance = Boolean(instance) && instance === this.instance;
          const snapshotRevision = Number(ds.liveLiftServerRevision || "0");
          const snapshotAck = Number(ds.liveLiftAckSeq || "0");
          assertSequence(snapshotRevision, "server revision");
          assertSequence(snapshotAck, "acknowledged sequence");
          const keepBase = sameInstance && snapshotRevision < this.serverRevision;
          const snapshot = keepBase ? this.authoritativeState : JSON.parse(ds.liveLiftState);
          const revision = keepBase ? this.serverRevision : snapshotRevision;
          const ack = sameInstance ? Math.max(this.ackSequence, snapshotAck) : snapshotAck;
          const retry = sameInstance ? this.pending.filter(({sequence}) => sequence > ack) : [];
          const hadUnacknowledged = retry.length > 0;
          const offline = sameInstance || ds.liveLiftReconnectConflict !== "discard"
            ? this.offlineQueue : [];
          const changed = !sameInstance && (this.pending.length > 0 || offline.length < this.offlineQueue.length);
          const now = performance.now();
          let nextSequence = (retry.at(-1)?.sequence ?? ack) + 1;
          let expired = false;
          for (const {createdAt, ...action} of offline) {
            if (now - createdAt <= 30_000 /* OFFLINE_ACTION_MAX_AGE_MS */) retry.push({...action, sequence: nextSequence++});
            else expired = true;
          }
          if (!isSafeInt(nextSequence)) err("LiveLift event sequence overflow");
          validateState(snapshot);

          this.timers?.resume(keepBase, ack);
          let replayed;
          let replayFailed = false;
          try {
            replayed = replay(view.actions, snapshot, retry, this.timers);
          } catch {
            replayFailed = true;
            retry.length = 0;
            replayed = snapshot;
            nextSequence = ack + 1;
          }
          this.render(replayed);
          this.pending = retry;
          this.recovery = retry.length ? {sent: null} : null;
          recoveryBlocked = sameInstance && (recoveryBlocked || replayFailed && hadUnacknowledged);
          this.instance = instance;
          this.ackSequence = ack;
          this.authoritativeState = snapshot;
          this.serverRevision = revision;
          this.nextSequence = nextSequence;
          this.state = replayed;
          this.reconnectPending = false;
          this.offline = false;
          this.offlineQueue = [];
          reportSync();
          if (replayFailed || changed || expired) interrupted(this,
            replayFailed ? "replay-conflict" : changed ? "instance-changed" : "offline-expired");
          if (expired) showStatus(el, "Offline actions expired.");
          if (replayFailed) err("LiveLift offline replay conflict; queued actions were dropped");
          this.recoverPending();
        };
        this.applyAuthoritative = (revision, state, ackSequence, timers) => {
          assertSequence(revision, "server revision");
          assertSequence(ackSequence, "acknowledged sequence");
          if (ackSequence >= this.nextSequence) err("LiveLift acknowledged an unsent action");
          validateState(state);

          const reset = this.reconnectPending;
          const fresh = reset || revision > this.serverRevision;
          const nextBase = fresh ? state : this.authoritativeState;
          const nextPending = (reset ? [] : this.pending).filter(({sequence}) => sequence > ackSequence);
          if (revision >= this.serverRevision) this.timers?.accept(timers, ackSequence);
          let nextState;
          let replayFailed = false;
          try {
            nextState = replay(view.actions, nextBase, nextPending, this.timers);
          } catch {
            replayFailed = true;
            nextPending.length = 0;
            nextState = nextBase;
          }
          if (!sameValue(nextState, this.state)) this.render(nextState);
          this.authoritativeState = nextBase;
          if (fresh) this.serverRevision = revision;
          this.ackSequence = Math.max(this.ackSequence, ackSequence);
          this.pending = nextPending;
          this.state = nextState;
          this.reconnectPending = false;
          // Issued sequences whose replay failed are ambiguous; do not create new ones
          // on this instance. A fresh mount/snapshot with a new instance can resume.
          if (replayFailed) {
            recoveryBlocked = true;
            interrupted(this, "replay-conflict");
          }
          reportSync();
          if (replayFailed) {
            this.recovery = null;
            err("LiveLift replay conflict; pending actions were dropped");
          }
        };
      }
      this.applyServerPatch = (revision, patch) => {
        if (!isSafeInt(revision) || revision <= this.serverRevision) return;
        if (!isObject(patch)) err("Invalid LiveLift server patch");
        for (const field of keysOf(patch)) {
          if (!serverFields.has(field)) err(`Server cannot patch client-owned field: ${field}`);
        }
        const nextState = {...this.state, ...patch};
        validateState(nextState);
        if (!sameValue(nextState, this.state)) this.render(nextState);
        this.state = nextState;
        this.serverRevision = revision;
      };
      if (serverFields.size && typeof this.handleEvent === "function") {
        const syncRef = this.handleEvent("live_lift:patch", ({id, revision, patch}) => {
          if (id === el.id) this.applyServerPatch(revision, patch);
        });
        this.cleanups.push(() => { if (syncRef && typeof this.removeHandleEvent === "function") this.removeHandleEvent(syncRef); });
      }
      if (!el.hasChildNodes() && typeof view.template === "string") {
        // Legacy string templates are generated from app-owned literals, never client state.
        el.innerHTML = view.template;
      }

      const listen = (type, fn, capture) => {
        el.addEventListener(type, fn, capture);
        this.cleanups.push(() => el.removeEventListener(type, fn, capture));
      };

      const onClick = (event) => {
        const control = event.target.closest(
          "[data-live-lift-action], [data-live-lift-server]",
        );
        if (!control || !el.contains(control)) return;

        const serverEvent = control.dataset.liveLiftServer;
        if (serverEvent) {
          const state = Object.fromEntries(Object.entries(this.state).filter(([key]) => !serverFields.has(key)));
          this.pushEvent(serverEvent, {state, revision: this.serverRevision});
          return;
        }

        this.runAction(control.dataset.liveLiftAction, control);
      };

      this.runAction = (actionName, control, paramsOverride = null) => {
        const action = hasOwn(view.actions, actionName) ? view.actions[actionName] : undefined;
        if (typeof action !== "function") err(`Unknown LiveLift action: ${actionName}`);

        const eventData = {
          value: "value" in control ? control.value : null,
          checked: "checked" in control ? control.checked : false,
          params: paramsOverride || (control.dataset.liveLiftParams ? JSON.parse(control.dataset.liveLiftParams) : {}),
        };
        const actionState = action(this.state, eventData);
        validateState(actionState);
        for (const field of serverFields) {
          if (hasOwn(actionState, field) && !Object.is(actionState[field], this.state[field])) {
            err(`Client action cannot change server-owned field: ${field}`);
          }
        }
        const nextState = {...actionState};
        for (const field of serverFields) nextState[field] = this.state[field];
        if (!sameValue(nextState, this.state)) this.render(nextState);
        this.state = nextState;
        return eventData;
      };

      this.sendOptimistic = (control, eventName, params) => {
        this.authoritativeBatch.flush();
        if (recoveryBlocked) err("LiveLift cannot resume this action sequence; reload the page");
        if (this.offlineQueue.length + this.pending.length >= 100) err("LiveLift pending action limit reached");
        if (!isSafeInt(this.nextSequence)) err("LiveLift event sequence overflow");
        validateEventParams(params);
        const sequence = this.nextSequence;
        const eventData = this.runAction(eventName, control, params);
        if (this.offline) {
          this.offlineQueue.push({action: eventName, params, eventData, createdAt: performance.now()});
          return;
        }
        this.nextSequence += 1;
        const pendingAction = {sequence, action: eventName, eventData, params};
        this.pending.push(pendingAction);
        reportSync();
        if (this.recovery) this.timers?.start(eventName, sequence);
        else pushOptimistic(pendingAction);
      };

      this.recoverPending = () => {
        if (!this.recovery || this.offline) return;
        const first = this.pending[0];
        if (!first) {
          this.recovery = null;
          return;
        }
        if (this.recovery.sent === first.sequence) return;
        this.recovery.sent = first.sequence;
        pushOptimistic(first);
      };

      const pushOptimistic = ({sequence, action, params}) => {
        this.timers?.start(action, sequence);
        const payload = {...params, _live_lift_seq: sequence};
        const epoch = this.connectionEpoch;
        const batch = this.authoritativeBatch;
        const url = globalThis.location?.href;
        // The prediction can remove its own control; target the stable component root.
        this.pushEventTo(el, action, payload, (reply) => {
          if (reply.disabled) {
            // LiveView patches before replying. Rollback can remove this island
            // without navigating or changing the surrounding LiveView.
            const sameView = url === globalThis.location?.href;
            const rollbackPatch = disposed && liveRoot?.isConnected &&
              this.connectionEpoch === epoch + 1 && this.authoritativeBatch === batch;
            if (sameView && (epoch === this.connectionEpoch || rollbackPatch) &&
                (!liveRoot || !reloadingViews.has(liveRoot))) {
              if (liveRoot) reloadingViews.add(liveRoot);
              window.location.reload();
            }
            return;
          }
          if (epoch !== this.connectionEpoch) return;
          if (reply.expected_seq !== undefined &&
              (reply.expected_seq !== reply.ack_seq + 1 || reply.expected_seq >= sequence)) {
            err("Invalid LiveLift action gap");
          }
          if (reply.expected_seq === undefined && !this.recovery) {
            this.authoritativeBatch.enqueue(reply);
            return;
          }
          this.authoritativeBatch.flush();
          this.applyAuthoritative(reply.revision, reply.state, reply.ack_seq, reply.timers);
          if (reply.expected_seq !== undefined && this.pending.some((item) => item.sequence === sequence)) {
            this.recovery ??= {sent: null};
          }
          this.recoverPending();
        });
      };

      const clearDebounce = (target) => {
        const entry = debouncedChanges.get(target);
        if (!entry) return;
        clearTimeout(entry.timer);
        debouncedChanges.delete(target);
        return entry;
      };

      const onOptimisticClick = (event) => {
        const control = event.target.closest("[phx-click]");
        if (!control || !el.contains(control)) return;
        const eventName = control.getAttribute("phx-click");
        if (!hasOwn(view.actions, eventName)) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        const params = Object.create(null);
        for (const attr of control.attributes) {
          if (attr.name.startsWith("phx-value-")) {
            const key = attr.name.slice(10);
            if (isUnsafeKey(key, "_live_lift_seq")) err(`Unsafe LiveLift event parameter: ${key}`);
            params[key] = attr.value;
          }
        }
        this.sendOptimistic(control, eventName, params);
      };

      const onOptimisticChange = (event) => {
        const control = event.target.closest("[phx-change]");
        if (!control || !el.contains(control)) return;
        const eventName = control.getAttribute("phx-change");
        if (!hasOwn(view.actions, eventName)) return;
        event.stopImmediatePropagation();
        const target = event.target;
        const textControl = target.matches('input:not([type="checkbox"]):not([type="radio"]), textarea');
        // Browsers fire change after input. Never suppress a new field in the same DOM slot.
        const field = target.name || target.id;
        const last = textControl ? lastTextValues.get(target) : null;
        if (event.type === "change" && last?.event === eventName && last.control === control &&
            last.field === field && last.value === target.value) {
          lastTextValues.delete(target);
          return;
        }
        if (event.type === "input" && target.matches('select, input[type="checkbox"], input[type="radio"]')) return;
        // Reconciliation can blur an input and fire change before the input render returns.
        if (textControl) lastTextValues.set(target, {event: eventName, control, field, value: target.value});
        try {
          const send = () => {
            if (!el.contains(target)) return;
            const params = control.tagName === "FORM"
              ? formParams(control, target)
              : {value: control.value, ...(control.name ? {[control.name]: control.value} : {})};
            this.sendOptimistic(control, eventName, params);
          };
          const debounce = target.getAttribute("phx-debounce");
          clearDebounce(target);
          if (debounce === null) {
            send();
          } else {
            const entry = {timer: null, send};
            debouncedChanges.set(target, entry);
            if (debounce !== "blur") {
              entry.timer = setTimeout(() => {
                if (debouncedChanges.get(target) !== entry) return;
                debouncedChanges.delete(target);
                send();
              }, debounce === "" ? 300 : Number(debounce));
            }
          }
        } catch (error) {
          if (textControl) {
            if (last) lastTextValues.set(target, last);
            else lastTextValues.delete(target);
          }
          throw error;
        }
        if (textControl && event.type === "change") lastTextValues.delete(target);
      };

      const onOptimisticBlur = (event) => clearDebounce(event.target)?.send();

      const onOptimisticSubmit = (event) => {
        const form = event.target.closest("form[phx-submit]");
        if (!form || !el.contains(form)) return;
        const eventName = form.getAttribute("phx-submit");
        if (!hasOwn(view.actions, eventName)) return;
        for (const control of debouncedChanges.keys()) if (form.contains(control)) clearDebounce(control);
        event.preventDefault();
        event.stopImmediatePropagation();
        this.sendOptimistic(form, eventName, formParams(form));
      };

      const legacyHandler = (attr, prop, prevent) => (event) => {
        const control = event.target.closest(`[data-live-lift-${attr}]`);
        if (!control || !el.contains(control)) return;
        if (prevent) event.preventDefault();
        this.runAction(control.dataset[prop], control);
      };

      if (optimistic) {
        view.setup?.(this, validateState, validateEventParams);
        listen("click", onOptimisticClick, true);
        listen("input", onOptimisticChange, true);
        listen("change", onOptimisticChange, true);
        listen("blur", onOptimisticBlur, true);
        listen("submit", onOptimisticSubmit, true);
      } else {
        listen("click", onClick);
      }
      listen("input", legacyHandler("input", "liveLiftInput"));
      listen("change", legacyHandler("change", "liveLiftChange"));
      listen("submit", legacyHandler("submit", "liveLiftSubmit", true));
      if (!serverRendered || refresh) this.render(this.state, null);
    },

    destroyed() {
      this.islandStatus = this.lastNotice = null;
      delete this.el.dataset.liveLiftStatus;
      if (this.loading) {
        this.loading = null;
        return;
      }
      this.cleanups?.splice(0).forEach((cleanup) => cleanup());
    },

    disconnected() {
      if (this.loading) {
        this.loading.disconnected = true;
        return;
      }
      if (this.optimistic) {
        this.authoritativeBatch.clear();
        this.timers?.suspend();
        this.connectionEpoch += 1;
        this.reconnectPending = true;
        this.offline = true;
      }
      islandStatus(this, "offline");
    },

    reconnected() {
      if (this.loading) this.loading.disconnected = false;
      else if (!this.optimistic) islandStatus(this, "online");
      // Optimistic islands stay offline until updated() accepts an authoritative snapshot.
    },

    updated() {
      if (this.islandStatus) islandStatus(this, this.islandStatus);
      if (this.loading) return;
      const ds = this.el.dataset;
      if (this.optimistic) {
        if (this.reconnectPending) {
          this.resetOptimisticSnapshot();
          return;
        }
        const revision = Number(ds.liveLiftServerRevision);
        if (isSafeInt(revision) && revision >= this.serverRevision) {
          const ack = Number(ds.liveLiftAckSeq || "0");
          if (!this.recovery && revision === this.serverRevision && ack === this.ackSequence) return;
          const state = JSON.parse(ds.liveLiftState);
          const timers = ds.liveLiftTimers;
          if (this.recovery) {
            this.authoritativeBatch.flush();
            this.applyAuthoritative(revision, state, ack, timers);
            this.recoverPending();
          } else {
            this.authoritativeBatch.enqueue({revision, state, ack_seq: ack, timers});
          }
        }
        return;
      }
      if (!this.serverFields.size) return;
      const revision = Number(ds.liveLiftServerRevision);
      if (!isSafeInt(revision) || revision <= this.serverRevision) return;
      const serverState = JSON.parse(ds.liveLiftState);
      validateState(serverState);
      const patch = {};
      for (const field of this.serverFields) {
        if (!hasOwn(serverState, field)) err(`Missing server-owned field: ${field}`);
        patch[field] = serverState[field];
      }
      this.applyServerPatch(revision, patch);
    },

    render(state = this.state, previousState = this.state) {
      const el = this.el;
      if (isArray(this.view.template) && typeof document !== "undefined") {
        const focused = el.contains(document.activeElement) ? document.activeElement : null;
        let selection;
        try {
          if (typeof focused?.selectionStart === "number") selection = [focused.selectionStart, focused.selectionEnd];
        } catch {}
        reconcile(el, renderNodes(this.view.template,
          {state, __previousState: previousState, [NATIVE_TEXT]: this.optimistic},
          this.viewRegistry, [], false, el));
        if (focused?.isConnected && document.activeElement !== focused) {
          focused.focus({preventScroll: true});
          try { if (selection) focused.setSelectionRange?.(...selection); } catch {}
        }
        return;
      }

      const readField = (field) => hasOwn(state, field) ? state[field] : err(`Unknown LiveLift state field: ${field}`);
      const updates = [];
      for (const node of el.querySelectorAll("[data-live-lift-text]")) {
        const value = display(readField(node.dataset.liveLiftText));
        updates.push(() => { node.textContent = value; });
      }
      for (const attribute of ["class", "title", "aria-label", "value"]) {
        for (const node of el.querySelectorAll(`[data-live-lift-bind-${attribute}]`)) {
          const value = display(readField(node.getAttribute(`data-live-lift-bind-${attribute}`)));
          updates.push(() => node.setAttribute(attribute, value));
        }
      }
      for (const node of el.querySelectorAll("[data-live-lift-show]")) {
        const hidden = isFalsy(readField(node.dataset.liveLiftShow));
        updates.push(() => { node.hidden = hidden; });
      }
      for (const apply of updates) apply();
    },
  };
}
