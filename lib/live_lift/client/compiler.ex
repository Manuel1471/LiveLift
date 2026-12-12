defmodule LiveLift.Client.Compiler do
  @moduledoc """
  Compiles LiveLift's deliberately small pure expression subset to JavaScript.

  Unsupported Elixir syntax raises instead of silently changing semantics.
  """

  alias LiveLift.Client.{Changeset, IR}

  @max_safe_integer 9_007_199_254_740_991
  @identifier ~r/^[a-zA-Z_$][a-zA-Z0-9_$]*\z/
  @reserved ~w(__proto__ prototype constructor)
  @js_reserved_words ~w(
    arguments await break case catch class const continue debugger default delete
    do else enum eval export extends false finally for function if implements
    import in instanceof interface let new null package private protected public
    return static super switch this throw true try typeof var void while with yield
  )

  @helper_definitions [
    {"__liveLiftInt",
     ~S"""
     function __liveLiftInt(value) {
       if (!Number.isSafeInteger(value)) throw new Error("LiveLift expected a safe integer");
       return value === 0 ? 0 : value;
     }
     """},
    {"__liveLiftFloatText",
     ~S"""
     function __liveLiftFloatText(value) {
       if (!Number.isFinite(value)) throw new Error("LiveLift expected a finite float");
       if (Object.is(value, -0)) return "-0.0";
       const [mantissa, exponent] = value.toExponential().split("e");
       const decimal = (digits) => digits.includes(".") ? digits : digits + ".0";
       const scientific = `${decimal(mantissa)}e${Number(exponent)}`;
       // Elixir uses scientific notation beyond the safe integer range and for very small values.
       if (Math.abs(value) >= 2 ** 53 || exponent <= -5) return scientific;
       const fixed = decimal(String(value));
       return scientific.length < fixed.length ? scientific : fixed;
     }
     """},
    {"__liveLiftFloat",
     ~S"""
     function __liveLiftFloat(value) {
       return {$live_lift_float: __liveLiftFloatText(value)};
     }
     """},
    {"__liveLiftIsFloat",
     ~S"""
     function __liveLiftIsFloat(value) {
       return value !== null && typeof value === "object" && !Array.isArray(value) &&
         Object.keys(value).length === 1 && Object.hasOwn(value, "$live_lift_float");
     }
     """},
    {"__liveLiftNumber",
     ~S"""
     function __liveLiftNumber(value) {
       if (__liveLiftIsFloat(value)) return Number(value.$live_lift_float);
       return __liveLiftInt(value);
     }
     """},
    {"__liveLiftArithmetic",
     ~S"""
     function __liveLiftArithmetic(left, right, operation) {
       const float = __liveLiftIsFloat(left) || __liveLiftIsFloat(right);
       left = __liveLiftNumber(left);
       right = __liveLiftNumber(right);
       const result = operation === "+" ? left + right : operation === "-" ? left - right : left * right;
       return float ? __liveLiftFloat(result) : __liveLiftInt(result);
     }
     """},
    {"__liveLiftUnary",
     ~S"""
     function __liveLiftUnary(value, operation) {
       const float = __liveLiftIsFloat(value);
       const result = operation === "-" ? -__liveLiftNumber(value) : +__liveLiftNumber(value);
       return float ? __liveLiftFloat(result) : __liveLiftInt(result);
     }
     """},
    {"__liveLiftGet",
     ~S"""
     function __liveLiftGet(value, key) {
       if (value === null || typeof value !== "object" || __liveLiftIsFloat(value) || !Object.hasOwn(value, key)) {
         throw new Error(`Missing LiveLift field: ${key}`);
       }
       return value[key];
     }
     """},
    {"__liveLiftEqual",
     ~S"""
     function __liveLiftEqual(left, right, exact = false) {
       if (__liveLiftIsFloat(left) || __liveLiftIsFloat(right)) {
         if (exact) return __liveLiftIsFloat(left) && __liveLiftIsFloat(right) &&
           left.$live_lift_float === right.$live_lift_float;
         if (!(typeof left === "number" || __liveLiftIsFloat(left)) ||
             !(typeof right === "number" || __liveLiftIsFloat(right))) return false;
         return __liveLiftNumber(left) === __liveLiftNumber(right);
       }
       if (left === right) return true;
       if (left === null || right === null || typeof left !== typeof right) return false;
       if (typeof left !== "object" || Array.isArray(left) !== Array.isArray(right)) return false;
       if (Array.isArray(left)) {
         return left.length === right.length && left.every((item, index) => __liveLiftEqual(item, right[index], exact));
       }
       const keys = Object.keys(left);
       return keys.length === Object.keys(right).length &&
         keys.every((key) => Object.hasOwn(right, key) && __liveLiftEqual(left[key], right[key], exact));
     }
     """},
    {"__liveLiftTruthy",
     "function __liveLiftTruthy(value) { return value !== false && value !== null; }\n"},
    {"__liveLiftCondFailure",
     ~S|function __liveLiftCondFailure() { throw new Error("LiveLift cond has no true clause"); }| <>
       "\n"},
    {"__liveLiftCaseFailure",
     ~S|function __liveLiftCaseFailure() { throw new Error("LiveLift case has no matching clause"); }| <>
       "\n"},
    {"__liveLiftHelperFailure",
     ~S|function __liveLiftHelperFailure(name) { throw new Error(`LiveLift helper has no matching clause: ${name}`); }| <>
       "\n"},
    {"__liveLiftMatch",
     ~S"""
     function __liveLiftMatch(value, pattern, bindings) {
       if (pattern.type === "wildcard") return true;
       if (pattern.type === "variable") {
         bindings[pattern.name] = value;
         return true;
       }
       if (pattern.type === "alias") {
         return __liveLiftMatch(value, pattern.left, bindings) &&
           __liveLiftMatch(value, pattern.right, bindings);
       }
       if (pattern.type === "literal") {
         const literal = pattern.value;
         if (__liveLiftIsFloat(value) || __liveLiftIsFloat(literal)) {
           return __liveLiftIsFloat(value) && __liveLiftIsFloat(literal) &&
             value.$live_lift_float === literal.$live_lift_float;
         }
         return value === literal;
       }
       if (pattern.type === "list") {
         return Array.isArray(value) && value.length === pattern.items.length &&
           pattern.items.every((item, index) => __liveLiftMatch(value[index], item, bindings));
       }
       if (pattern.type === "cons") {
         return Array.isArray(value) && value.length > 0 &&
           __liveLiftMatch(value[0], pattern.head, bindings) &&
           __liveLiftMatch(value.slice(1), pattern.tail, bindings);
       }
       if (pattern.type === "map") {
         return value !== null && typeof value === "object" && !Array.isArray(value) &&
           !__liveLiftIsFloat(value) && pattern.entries.every(([key, item]) =>
             Object.hasOwn(value, key) && __liveLiftMatch(value[key], item, bindings));
       }
       throw new Error(`Unknown LiveLift case pattern: ${pattern.type}`);
     }
     """},
    {"__liveLiftList",
     ~S"""
     function __liveLiftList(value) {
       if (!Array.isArray(value)) throw new Error("LiveLift expected a list");
       return value;
     }
     """},
    {"__liveLiftListDelete",
     ~S"""
     function __liveLiftListDelete(list, value) {
       list = __liveLiftList(list);
       const index = list.findIndex((item) => __liveLiftEqual(item, value, true));
       if (index < 0) return list;
       return list.slice(0, index).concat(list.slice(index + 1));
     }
     """},
    {"__liveLiftListEdit",
     ~S"""
     function __liveLiftListEdit(list, index, operation, value) {
       list = __liveLiftList(list);
       index = __liveLiftInt(index);
       if (operation === "insert_at") {
         if (list.length >= 10000) throw new Error("LiveLift list length limit exceeded");
         if (index < 0) index = Math.max(0, list.length + index + 1);
         return list.slice(0, index).concat([value], list.slice(index));
       }
       if (index < 0) index += list.length;
       if (index < 0 || index >= list.length) return list;
       if (operation === "delete_at") return list.slice(0, index).concat(list.slice(index + 1));
       return list.slice(0, index).concat([value], list.slice(index + 1));
     }
     """},
    {"__liveLiftMap",
     ~S"""
     function __liveLiftMap(value) {
       if (!value || typeof value !== "object" || Array.isArray(value) || __liveLiftIsFloat(value)) {
         throw new Error("LiveLift expected a map");
       }
       return value;
     }
     """},
    {"__liveLiftMapPut",
     ~S"""
     function __liveLiftMapPut(map, key, value) {
       map = __liveLiftMap(map);
       return {...map, [key]: value};
     }
     """},
    {"__liveLiftMapUpdate",
     ~S"""
     function __liveLiftMapUpdate(map, updates) {
       map = __liveLiftMap(map);
       for (const key of Object.keys(updates)) {
         if (!Object.hasOwn(map, key)) throw new Error(`Missing LiveLift map key: ${key}`);
       }
       return {...map, ...updates};
     }
     """},
    {"__liveLiftAssignNew",
     ~S"""
     function __liveLiftAssignNew(map, key, fallback) {
       map = __liveLiftMap(map);
       return Object.hasOwn(map, key) ? map : {...map, [key]: fallback()};
     }
     """},
    {"__liveLiftMapGet",
     ~S"""
     function __liveLiftMapGet(map, key, fallback) {
       map = __liveLiftMap(map);
       return Object.hasOwn(map, key) ? map[key] : fallback;
     }
     """},
    {"__liveLiftMapMerge",
     ~S"""
     function __liveLiftMapMerge(left, right) {
       return {...__liveLiftMap(left), ...__liveLiftMap(right)};
     }
     """},
    {"__liveLiftMapDelete",
     ~S"""
     function __liveLiftMapDelete(map, key) {
       map = __liveLiftMap(map);
       const result = {...map};
       delete result[key];
       return result;
     }
     """},
    {"__liveLiftMapTake",
     ~S"""
     function __liveLiftMapTake(map, keys) {
       map = __liveLiftMap(map);
       const result = {};
       for (const key of keys) {
         if (Object.hasOwn(map, key)) result[key] = map[key];
       }
       return result;
     }
     """},
    {"__liveLiftRem",
     ~S"""
     function __liveLiftRem(left, right) {
       left = __liveLiftInt(left);
       right = __liveLiftInt(right);
       if (right === 0) throw new Error("LiveLift division by zero");
       return __liveLiftInt(left % right);
     }
     """},
    {"__liveLiftString",
     ~S"""
     function __liveLiftString(value) {
       if (typeof value !== "string") throw new Error("LiveLift expected a string");
       return value;
     }
     """},
    {"__liveLiftContains",
     ~S"""
     function __liveLiftContains(value, patterns) {
       const text = __liveLiftString(value);
       if (typeof patterns === "string") return text.includes(patterns);
       if (!Array.isArray(patterns)) throw new Error("LiveLift expected a string or list of strings");
       return patterns.some((pattern) => text.includes(__liveLiftString(pattern)));
     }
     """},
    {"__liveLiftTrim",
     ~S"""
     function __liveLiftTrim(value) {
       // Elixir trims U+0085 but leaves U+FEFF; JavaScript trim() does the reverse.
       return __liveLiftString(value).replace(/^[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+|[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+$/g, "");
     }
     """},
    {"__liveLiftDowncase",
     ~S"""
     function __liveLiftDowncase(value) {
       return Array.from(__liveLiftString(value), (character) => character.toLowerCase()).join("");
     }
     """},
    {"__liveLiftSplitFromMatches",
     ~S"""
     function __liveLiftSplitFromMatches(text, matches, trim, parts) {
       if (parts === 1) return trim && text === "" ? [] : [text];
       const result = [];
       const append = (piece) => {
         if (trim && piece === "") return false;
         if (result.length >= 10000) throw new Error("LiveLift list length limit exceeded");
         result.push(piece);
         return true;
       };
       let cursor = 0;
       for (const [position, length] of matches) {
         if (append(text.slice(cursor, position)) && parts !== null && result.length === parts - 1) {
           append(text.slice(position + length));
           return result;
         }
         cursor = position + length;
       }
       append(text.slice(cursor));
       return result;
     }
     """},
    {"__liveLiftSplitPositions",
     ~S"""
     function* __liveLiftSplitPositions(text, pattern) {
       if (pattern === "") {
         if (typeof Intl === "undefined" || typeof Intl.Segmenter !== "function") {
           throw new Error("LiveLift requires Intl.Segmenter for String.split with an empty pattern");
         }
         __liveLiftGraphemes ??= new Intl.Segmenter(undefined, {granularity: "grapheme"});
         yield [0, 0];
         for (const part of __liveLiftGraphemes.segment(text)) yield [part.index + part.segment.length, 0];
         return;
       }
       const patterns = typeof pattern === "string" ? [pattern] : pattern;
       if (!Array.isArray(patterns) || patterns.some((item) => typeof item !== "string" || item === "")) {
         throw new Error("LiveLift String.split expects a string or list of nonempty strings");
       }
       let cursor = 0;
       while (cursor < text.length) {
         let position = -1;
         let length = 0;
         for (const item of patterns) {
           const found = text.indexOf(item, cursor);
           if (found >= 0 && (position < 0 || found < position || (found === position && item.length > length))) {
             position = found;
             length = item.length;
           }
         }
         if (position < 0) return;
         yield [position, length];
         cursor = position + length;
       }
     }
     """},
    {"__liveLiftSplit",
     ~S"""
     function __liveLiftSplit(text, pattern, trim, parts) {
       text = __liveLiftString(text);
       if (typeof pattern !== "string" &&
           (!Array.isArray(pattern) || pattern.some((item) => typeof item !== "string" || item === ""))) {
         throw new Error("LiveLift String.split expects a string or list of nonempty strings");
       }
       return __liveLiftSplitFromMatches(text, __liveLiftSplitPositions(text, pattern), trim, parts);
     }
     """},
    {"__liveLiftSplitWhitespace",
     ~S"""
     function __liveLiftSplitWhitespace(text) {
       text = __liveLiftString(text);
       const whitespace = /[\u0009-\u000d\u0020\u0085\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+/g;
       const matches = (function* () {
         for (const match of text.matchAll(whitespace)) yield [match.index, match[0].length];
       })();
       return __liveLiftSplitFromMatches(text, matches, true, null);
     }
     """},
    {"__liveLiftReplace",
     ~S"""
     function __liveLiftReplace(text, pattern, replacement, global) {
       text = __liveLiftString(text);
       if (typeof pattern !== "string" &&
           (!Array.isArray(pattern) || pattern.some((item) => typeof item !== "string" || item === ""))) {
         throw new Error("LiveLift String.replace expects a string or list of nonempty strings");
       }
       if (typeof replacement !== "string" && typeof replacement !== "function") {
         throw new Error("LiveLift String.replace expects a string or one-argument callback");
       }
       let output = "";
       let cursor = 0;
       for (const [position, length] of __liveLiftSplitPositions(text, pattern)) {
         const matched = text.slice(position, position + length);
         const substituted = typeof replacement === "function" ? __liveLiftReplacementIodata(replacement(matched)) : replacement;
         output += text.slice(cursor, position) + substituted;
         if (output.length > 1048576) throw new Error("LiveLift state size limit exceeded");
         cursor = position + length;
         if (!global) break;
       }
       output += text.slice(cursor);
       if (output.length > 1048576) throw new Error("LiveLift state size limit exceeded");
       return output;
     }
     """},
    {"__liveLiftReplacementIodata",
     ~S"""
     function __liveLiftReplacementIodata(value) {
       const bytes = [];
       const encoder = new TextEncoder();
       const append = (part) => {
         if (typeof part === "string") {
           for (const byte of encoder.encode(part)) bytes.push(byte);
         } else if (Number.isInteger(part) && part >= 0 && part <= 255) {
           bytes.push(part);
         } else if (Array.isArray(part)) {
           for (const item of part) append(item);
         } else {
           throw new Error("LiveLift String.replace callback expects valid iodata");
         }
         if (bytes.length > 1048576) throw new Error("LiveLift state size limit exceeded");
       };
       append(value);
       try { return new TextDecoder("utf-8", {fatal: true, ignoreBOM: true}).decode(new Uint8Array(bytes)); }
       catch { throw new Error("LiveLift String.replace callback returned invalid UTF-8"); }
     }
     """},
    {"__liveLiftGraphemes", "let __liveLiftGraphemes;\n"},
    {"__liveLiftStringLength",
     ~S"""
     function __liveLiftStringLength(value) {
       if (typeof Intl === "undefined" || typeof Intl.Segmenter !== "function") throw new Error("LiveLift requires Intl.Segmenter for String.length/1");
       __liveLiftGraphemes ??= new Intl.Segmenter(undefined, {granularity: "grapheme"});
       let count = 0;
       for (const _segment of __liveLiftGraphemes.segment(__liveLiftString(value))) count += 1;
       return count;
     }
     """},
    {"__liveLiftAnd",
     "function __liveLiftAnd(left, right) { return __liveLiftTruthy(left) ? right() : left; }\n"},
    {"__liveLiftOr",
     "function __liveLiftOr(left, right) { return __liveLiftTruthy(left) ? left : right(); }\n"},
    {"__liveLiftMember",
     ~S"""
     function __liveLiftMember(list, value) {
       return __liveLiftList(list).some((item) => __liveLiftEqual(item, value));
     }
     """},
    {"__liveLiftFind",
     ~S"""
     function __liveLiftFind(list, fallback, predicate) {
       for (const item of __liveLiftList(list)) {
         if (__liveLiftTruthy(predicate(item))) return item;
       }
       return fallback;
     }
     """},
    {"__liveLiftReduce",
     ~S"""
     function __liveLiftReduce(list, initial, callback, seeded) {
       list = __liveLiftList(list);
       if (!seeded && list.length === 0) throw new Error("LiveLift Enum.reduce/2 requires a nonempty list");
       let accumulator = seeded ? initial : list[0];
       for (let index = seeded ? 0 : 1; index < list.length; index += 1) {
         accumulator = callback(list[index], accumulator);
       }
       return accumulator;
     }
     """},
    {"__liveLiftStringCompare",
     ~S"""
     function __liveLiftStringCompare(left, right) {
       const a = Array.from(left, (character) => character.codePointAt(0));
       const b = Array.from(right, (character) => character.codePointAt(0));
       for (let index = 0; index < Math.min(a.length, b.length); index += 1) {
         if (a[index] !== b[index]) return a[index] < b[index] ? -1 : 1;
       }
       return Math.sign(a.length - b.length);
     }
     """},
    {"__liveLiftTermRank",
     ~S"""
     function __liveLiftTermRank(value) {
       if (typeof value === "number" || __liveLiftIsFloat(value)) return 0;
       if (value === null || typeof value === "boolean") return 1;
       if (value !== null && typeof value === "object" && !Array.isArray(value)) return 2;
       if (Array.isArray(value)) return 3;
       if (typeof value === "string") return 4;
       throw new Error("LiveLift expected a sortable state value");
     }
     """},
    {"__liveLiftTermCompare",
     ~S"""
     function __liveLiftTermCompare(left, right) {
       const leftRank = __liveLiftTermRank(left);
       const rightRank = __liveLiftTermRank(right);
       if (leftRank !== rightRank) return Math.sign(leftRank - rightRank);
       if (leftRank === 0) return Math.sign(__liveLiftNumber(left) - __liveLiftNumber(right));
       if (leftRank === 1) {
         const name = (value) => value === null ? "nil" : String(value);
         return __liveLiftStringCompare(name(left), name(right));
       }
       if (leftRank === 4) return __liveLiftStringCompare(left, right);
       if (leftRank === 3) {
         for (let index = 0; index < Math.min(left.length, right.length); index += 1) {
           const order = __liveLiftTermCompare(left[index], right[index]);
           if (order !== 0) return order;
         }
         return Math.sign(left.length - right.length);
       }
       const leftKeys = Object.keys(left).sort(__liveLiftStringCompare);
       const rightKeys = Object.keys(right).sort(__liveLiftStringCompare);
       if (leftKeys.length !== rightKeys.length) return Math.sign(leftKeys.length - rightKeys.length);
       for (let index = 0; index < leftKeys.length; index += 1) {
         const order = __liveLiftStringCompare(leftKeys[index], rightKeys[index]);
         if (order !== 0) return order;
       }
       for (const key of leftKeys) {
         const order = __liveLiftTermCompare(left[key], right[key]);
         if (order !== 0) return order;
       }
       return 0;
     }
     """},
    {"__liveLiftSortBy",
     ~S"""
     function __liveLiftSortBy(list, mapper) {
       const projected = __liveLiftList(list).map((item, index) => ({item, index, key: mapper(item)}));
       projected.sort((left, right) => __liveLiftTermCompare(left.key, right.key) || left.index - right.index);
       return projected.map(({item}) => item);
     }
     """},
    {"__liveLiftCount",
     ~S"""
     function __liveLiftCount(list, predicate) {
       let count = 0;
       for (const item of __liveLiftList(list)) {
         if (__liveLiftTruthy(predicate(item))) count += 1;
       }
       return count;
     }
     """},
    {"__liveLiftChardata",
     ~S"""
     function __liveLiftChardata(value) {
       if (typeof value === "string") return value;
       if (typeof value === "number") {
         if (!Number.isSafeInteger(value) || value < 0 || value > 0x10ffff ||
             (value >= 0xd800 && value <= 0xdfff)) throw new Error("LiveLift expected a Unicode code point");
         return String.fromCodePoint(value);
       }
       if (Array.isArray(value)) return value.map(__liveLiftChardata).join("");
       throw new Error("LiveLift expected chardata");
     }
     """},
    {"__liveLiftJoinValue",
     ~S"""
     function __liveLiftJoinValue(value) {
       if (value === null) return "";
       if (typeof value === "string") return value;
       if (typeof value === "boolean") return String(value);
       if (__liveLiftIsFloat(value)) return value.$live_lift_float;
       if (typeof value === "number") return String(__liveLiftInt(value));
       if (Array.isArray(value)) return __liveLiftChardata(value);
       throw new Error("LiveLift Enum.join expects String.Chars values");
     }
     """},
    {"__liveLiftJoin",
     ~S"""
     function __liveLiftJoin(list, separator) {
       list = __liveLiftList(list);
       separator = __liveLiftString(separator);
       return list.map(__liveLiftJoinValue).join(separator);
     }
     """},
    {"__liveLiftFlatMap",
     ~S"""
     function __liveLiftFlatMap(list, callback) {
       const result = [];
       for (const item of __liveLiftList(list)) {
         const part = __liveLiftList(callback(item));
         if (result.length + part.length > 10000) throw new Error("LiveLift list length limit exceeded");
         for (const value of part) result.push(value);
       }
       return result;
     }
     """},
    {"__liveLiftWithIndex",
     ~S"""
     function __liveLiftWithIndex(list, callback) {
       return __liveLiftList(list).map((item, index) => callback(item, index));
     }
     """},
    {"__liveLiftTake",
     ~S"""
     function __liveLiftTake(list, count) {
       list = __liveLiftList(list);
       count = __liveLiftInt(count);
       return count < 0 ? list.slice(Math.max(list.length + count, 0)) : list.slice(0, count);
     }
     """},
    {"__liveLiftDrop",
     ~S"""
     function __liveLiftDrop(list, count) {
       list = __liveLiftList(list);
       count = __liveLiftInt(count);
       return count < 0 ? list.slice(0, Math.max(list.length + count, 0)) : list.slice(count);
     }
     """},
    {"__liveLiftUniq",
     ~S"""
     function __liveLiftUniq(list) {
       const output = [];
       for (const item of __liveLiftList(list)) {
         if (!output.some((existing) => __liveLiftEqual(existing, item))) output.push(item);
       }
       return output;
     }
     """}
  ]

  @helper_names MapSet.new(Enum.map(@helper_definitions, &elem(&1, 0)))
  @helper_deps Map.new(@helper_definitions, fn {name, source} ->
                 refs =
                   Regex.scan(~r/\b__liveLift[A-Za-z0-9_]+\b/, source)
                   |> List.flatten()
                   |> Enum.filter(&(&1 != name and MapSet.member?(@helper_names, &1)))
                   |> Enum.uniq()

                 {name, refs}
               end)

  @changeset_helpers ~S"""
  function __liveLiftChangeset(data, params, fields, rules, projection) {
    data = __liveLiftMap(data);
    params = __liveLiftMap(params);
    const changes = Object.create(null);
    const errors = Object.create(null);
    const base = (field) => Object.hasOwn(data, field) ? data[field] : null;
    const value = (field) => Object.hasOwn(changes, field) ? changes[field] : base(field);
    const blank = (value) => value === null || (typeof value === "string" && __liveLiftTrim(value) === "");
    let valid = true;
    const addError = (field, message, meta = {}) => {
      (errors[field] ??= []).unshift([message, meta]);
      valid = false;
    };

    for (const field of fields) {
      if (base(field) !== null) __liveLiftString(base(field));
      if (!Object.hasOwn(params, field)) continue;
      const input = params[field];
      if (input !== null && typeof input !== "string") {
        addError(field, "is invalid");
        continue;
      }
      const cast = blank(input) ? null : input;
      if (cast !== base(field)) changes[field] = cast;
    }

    for (const [operation, field, options] of rules) {
      if (operation === "required") {
        for (const required of field) {
          if (errors[required] || !blank(value(required))) continue;
          delete changes[required];
          addError(required, "can't be blank");
        }
      } else if (Object.hasOwn(changes, field) && changes[field] !== null) {
        const changed = changes[field];
        if (operation === "length") {
          const length = __liveLiftStringLength(changed);
          if (options.is !== undefined && length !== options.is) {
            addError(field, "should be %{count} character(s)", {count: options.is});
          } else if (options.min !== undefined && length < options.min) {
            addError(field, "should be at least %{count} character(s)", {count: options.min});
          } else if (options.max !== undefined && length > options.max) {
            addError(field, "should be at most %{count} character(s)", {count: options.max});
          }
        } else if (!new RegExp(options, "u").test(changed)) {
          addError(field, "has invalid format");
        }
      }
    }

    if (projection === "valid") return valid;
    const [kind, field, showErrors] = projection;
    if (kind === "used") {
      return __liveLiftUsedFormField(params, field);
    }
    if (kind === "errors") return showErrors ? (errors[field] ?? []) : [];
    if (kind === "input" && !Object.hasOwn(changes, field) && Object.hasOwn(params, field)) {
      return params[field];
    }
    return value(field);
  }
  function __liveLiftUsedFormField(params, field) {
    if (field.startsWith("_unused_") || !Object.hasOwn(params, field) ||
        Object.hasOwn(params, "_unused_" + field)) return false;
    const value = params[field];
    return value && typeof value === "object" && !Array.isArray(value)
      ? Object.keys(value).some((key) => __liveLiftUsedFormField(value, key))
      : true;
  }
  """

  @form_helpers ~S"""
  const __liveLiftFormListeners = new WeakMap();
  function __liveLiftFormParams(events, root, serialize) {
    const used = new WeakSet();
    const tracks = (form) => events.includes(form.getAttribute("phx-change")) ||
      events.includes(form.getAttribute("phx-submit"));
    const markSubmitted = (form) => {
      if (tracks(form)) for (const control of form.elements) used.add(control);
    };

    __liveLiftFormListeners.get(root)?.abort();
    const listeners = new AbortController();
    __liveLiftFormListeners.set(root, listeners);
    root.addEventListener("submit", ({target}) => markSubmitted(target),
      {capture: true, signal: listeners.signal});
    root.addEventListener("reset", ({target}) => {
      if (target.elements) for (const control of target.elements) used.delete(control);
    }, {capture: true, signal: listeners.signal});

    return (form, target) => {
      if (!tracks(form) || !target) return serialize(form);
      used.add(target);
      if (form.hasAttribute("phx-no-unused-field")) return serialize(form);
      const entries = new FormData(form);
      for (const control of form.elements) {
        const name = control.name;
        if (!name || !entries.has(name) || used.has(control) || control.type === "hidden" ||
            control.hasAttribute("phx-no-unused-field")) continue;
        const unused = name.replace(/\w+(?=\]?$)/, "_unused_$&");
        if (!entries.has(unused)) entries.append(unused, "");
      }
      return serialize(form, target, entries);
    };
  }
  """

  @timer_source Path.expand("../../../assets/js/live_lift/component_timers.js", __DIR__)
  @external_resource @timer_source
  @timer_runtime File.read!(@timer_source)
  @class_source Path.expand("../../../assets/js/live_lift/class_commands.js", __DIR__)
  @external_resource @class_source
  @class_runtime File.read!(@class_source)
  @local_source Path.expand("../../../assets/js/live_lift/local_actions.js", __DIR__)
  @external_resource @local_source
  @local_runtime File.read!(@local_source)
  @draft_source Path.expand("../../../assets/js/live_lift/form_drafts.js", __DIR__)
  @external_resource @draft_source
  @draft_runtime File.read!(@draft_source)
  @text_source Path.expand("../../../assets/js/live_lift/preformatted_text.js", __DIR__)
  @external_resource @text_source
  @text_runtime File.read!(@text_source)
  @table_source Path.expand("../../../assets/js/live_lift/table_sections.js", __DIR__)
  @external_resource @table_source
  @table_runtime File.read!(@table_source)
  @svg_source Path.expand("../../../assets/js/live_lift/svg_elements.js", __DIR__)
  @external_resource @svg_source
  @svg_runtime File.read!(@svg_source)
  @select_source Path.expand("../../../assets/js/live_lift/select_options.js", __DIR__)
  @external_resource @select_source
  @select_runtime File.read!(@select_source)

  @spec compile_module(module()) :: String.t()
  def compile_module(module) do
    {entries, template} = compile_parts(module)
    timers = timer_specs(component_timers(module))
    formatters = template_formatters(template)
    changeset = changeset_helpers([timers | entries])
    formatter_js = formatter_sources(formatters)

    template_js =
      if is_list(template),
        do: "export const template = #{template_javascript(template, formatters)};\n",
        else: ""

    helpers = used_helpers([changeset, formatter_js, timers, template_js | entries])

    "// Generated by LiveLift. Do not edit.\n" <>
      helpers <>
      changeset <>
      formatter_js <>
      "export const actions = {\n" <>
      Enum.map_join(entries, ",\n", &("  " <> &1)) <>
      "\n};\n" <>
      "export const timers = #{timers};\n" <>
      template_js
  end

  @spec compile_registry([module()]) :: String.t()
  def compile_registry(modules) do
    modules |> registry_parts() |> registry_javascript()
  end

  defp registry_javascript({header, views}) do
    header <> Enum.map_join(views, ",\n", & &1.entry) <> "\n};\n"
  end

  defp registry_parts(modules) do
    modules = modules |> expand_components() |> Enum.sort()

    views =
      modules
      |> Enum.map(fn module ->
        {actions, template} = compile_parts(module)

        unless is_list(template) do
          raise ArgumentError, "#{inspect(module)} has no client_template"
        end

        name = module |> Atom.to_string() |> String.replace_prefix("Elixir.", "")

        drafts? = Enum.any?(template, &draft_field?/1)
        formatters = template_formatters(template)
        prefix = "  #{Jason.encode!(name)}: {actions: {"

        entry =
          prefix <>
            Enum.join(actions, ", ") <>
            "}, " <>
            "template: #{template_javascript(template, formatters)}, component: #{function_exported?(module, :__live_lift_component__, 0)}" <>
            registry_timers(module) <>
            registry_prepare(module, template, drafts?) <>
            registry_local_actions(module) <> "}"

        %{
          module: module,
          prefix: prefix,
          actions: actions,
          entry: entry,
          drafts?: drafts?,
          formatters: formatters
        }
      end)

    entries = Enum.map(views, & &1.entry)
    changeset = changeset_helpers(entries)

    form =
      if Enum.any?(entries, &String.contains?(&1, "__liveLiftFormParams(")),
        do: @form_helpers,
        else: ""

    timer =
      if Enum.any?(modules, &(map_size(component_timers(&1)) > 0)),
        do: @timer_runtime,
        else: ""

    class =
      if Enum.any?(entries, &String.contains?(&1, "__liveLiftPrepareClasses(")),
        do: @class_runtime,
        else: ""

    draft = if Enum.any?(views, & &1.drafts?), do: @draft_runtime, else: ""
    formatter = formatter_sources(Enum.flat_map(views, & &1.formatters))

    local =
      if Enum.any?(entries, &String.contains?(&1, "__liveLiftLocalActions(hook,")),
        do: @local_runtime,
        else: ""

    helpers = used_helpers([changeset, form, timer, class, draft, formatter, local | entries])

    header =
      "// Generated by LiveLift. Do not edit.\n" <>
        helpers <>
        changeset <>
        form <>
        timer <>
        class <>
        draft <>
        formatter <>
        local <>
        "export const views = {\n"

    {header, views}
  end

  defp used_helpers(sources) do
    initial =
      sources
      |> Enum.flat_map(fn source ->
        Regex.scan(~r/\b__liveLift[A-Za-z0-9_]+\b/, source) |> List.flatten()
      end)
      |> Enum.filter(&MapSet.member?(@helper_names, &1))

    needed = expand_helper_deps(initial, MapSet.new())

    @helper_definitions
    |> Enum.filter(fn {name, _source} -> MapSet.member?(needed, name) end)
    |> Enum.map_join(fn {_name, source} -> source end)
  end

  defp expand_helper_deps([], seen), do: seen

  defp expand_helper_deps([name | rest], seen) do
    if MapSet.member?(seen, name) do
      expand_helper_deps(rest, seen)
    else
      deps = Map.get(@helper_deps, name, [])
      expand_helper_deps(deps ++ rest, MapSet.put(seen, name))
    end
  end

  defp template_javascript(template, formatters) do
    Enum.reduce(formatters, Jason.encode!(template), fn {name, _source}, js ->
      "#{name}(#{js})"
    end)
  end

  defp formatter_sources(formatters) do
    formatters |> Enum.uniq() |> Enum.map_join(&elem(&1, 1))
  end

  defp template_formatters(template) do
    [
      {"__liveLiftPrepareText", @text_runtime, &normalized_text_bindings?/3},
      {"__liveLiftPrepareTables", @table_runtime,
       fn tag, children, _svg ->
         tag == "table" and Enum.any?(children, &match?(%{tag: "tr"}, &1))
       end},
      {"__liveLiftPrepareSvg", @svg_runtime, fn tag, _children, _svg -> tag == "svg" end},
      {"__liveLiftPrepareSelects", @select_runtime,
       fn tag, _children, svg? -> tag == "select" and not svg? end}
    ]
    |> Enum.filter(fn {_name, _source, predicate} ->
      template_matches?(template, predicate, false)
    end)
    |> Enum.map(fn {name, source, _predicate} -> {name, source} end)
  end

  defp template_matches?(nodes, predicate, in_svg?) when is_list(nodes) do
    Enum.any?(nodes, fn
      %{tag: tag, children: children} ->
        tag = String.downcase(tag, :ascii)
        svg? = in_svg? or tag == "svg"

        predicate.(tag, children, svg?) or
          template_matches?(children, predicate, svg? and tag not in ~w(title desc))

      _ ->
        false
    end)
  end

  defp template_matches?(_nodes, _predicate, _in_svg?), do: false

  defp normalized_text_bindings?(tag, children, svg?) do
    (svg? or tag in ~w(pre textarea)) and Enum.any?(children, &(&1.type == "binding")) and
      Enum.all?(children, &(&1.type in ~w(text binding element)))
  end

  defp changeset_helpers(entries) do
    if Enum.any?(entries, &String.contains?(&1, "__liveLiftChangeset(")),
      do: @changeset_helpers,
      else: ""
  end

  defp registry_prepare(module, template, drafts?) do
    events =
      for {event, _args, body} <- module.__live_lift_client_actions__(),
          uses_form_metadata?(body),
          do: event

    bindings = class_bindings(template)

    calls =
      [
        if(map_size(bindings) > 0,
          do: "__liveLiftPrepareClasses(root, #{Jason.encode!(bindings)});"
        ),
        if(drafts?, do: "__liveLiftPrepareDrafts(root);"),
        if(events != [],
          do: "return __liveLiftFormParams(#{Jason.encode!(events)}, root, serialize);"
        )
      ]
      |> Enum.reject(&is_nil/1)

    if calls == [], do: "", else: ", prepare: (root, serialize) => {#{Enum.join(calls, " ")}}"
  end

  defp draft_field?(%{attrs: attrs, children: children}) do
    Enum.any?(attrs, &Map.get(&1, :draft_field, false)) or Enum.any?(children, &draft_field?/1)
  end

  defp draft_field?(_node), do: false

  defp class_bindings(nodes) do
    Map.new(
      Enum.flat_map(nodes, fn
        %{attrs: attrs, children: children} ->
          bindings =
            for %{name: "phx-click", value: encoded, preserves_classes: true} <- attrs,
                do: {encoded, Jason.decode!(encoded)}

          bindings ++ Map.to_list(class_bindings(children))

        _ ->
          []
      end)
    )
  end

  defp uses_form_metadata?(body) do
    {_ast, uses?} =
      Macro.prewalk(body, false, fn
        {{:., _, [{:__aliases__, _, [:Phoenix, :Component]}, :used_input?]}, _, [_]} = node, _ ->
          {node, true}

        node, uses? ->
          {node, uses?}
      end)

    uses?
  end

  defp registry_local_actions(module) do
    with true <- function_exported?(module, :__live_lift_local_actions__, 0),
         actions when map_size(actions) > 0 <- module.__live_lift_local_actions__() do
      ", setup: (hook, validate, validateParams) => __liveLiftLocalActions(hook, #{Jason.encode!(actions)}, validate, validateParams)"
    else
      _ -> ""
    end
  end

  defp registry_timers(module) do
    case component_timers(module) do
      timers when map_size(timers) == 0 ->
        ""

      timers ->
        ", timers: (hook, validate) => createComponentTimers(#{timer_specs(timers)}, hook, validate)"
    end
  end

  defp timer_specs(timers) do
    bindings =
      Enum.map_join(timers, ", ", fn {event, timer} ->
        "#{Jason.encode!(event)}: #{timer_spec(timer)}"
      end)

    "{#{bindings}}"
  end

  defp timer_spec(%{delay: delay, action: {name, args, body}}),
    do: "{delay: #{delay}, #{compile_action(name, args, body)}}"

  defp timer_spec(timer), do: timer |> LiveLift.FloatWire.encode() |> Jason.encode!()

  defp component_timers(module) do
    if function_exported?(module, :__live_lift_component_timers__, 0),
      do: module.__live_lift_component_timers__(),
      else: %{}
  end

  @doc "Returns the registry and a source map for Elixir templates and native event handlers."
  def compile_registry_with_map(modules, output_name) do
    {header, views} = registry = registry_parts(modules)
    lines = Enum.map(views, &view_source_segments/1)

    sources =
      lines
      |> Enum.flat_map(fn segments ->
        Enum.map(segments, fn {_column, {file, _line}} -> file end)
      end)
      |> Enum.uniq()

    source_indexes = sources |> Enum.with_index() |> Map.new()
    header_lines = length(:binary.matches(header, "\n"))

    mappings =
      lines
      |> Enum.map_reduce({0, 0}, fn segments, {source, line} ->
        {encoded, {_column, source, line}} =
          Enum.map_reduce(segments, {0, source, line}, fn
            {column, {file, source_line}}, {previous_column, previous_source, previous_line} ->
              source = Map.fetch!(source_indexes, file)
              line = source_line - 1

              segment =
                [column - previous_column, source - previous_source, line - previous_line, 0]
                |> Enum.map_join(&vlq/1)

              {segment, {column, source, line}}
          end)

        {Enum.join(encoded, ","), {source, line}}
      end)
      |> elem(0)
      |> Enum.join(";")

    map = %{
      version: 3,
      file: Path.basename(output_name),
      sources: Enum.map(sources, &Path.relative_to_cwd/1),
      sourcesContent: Enum.map(sources, &File.read!/1),
      names: [],
      mappings: String.duplicate(";", header_lines) <> mappings
    }

    {registry_javascript(registry), Jason.encode!(map)}
  end

  defp view_source_segments(%{module: module, prefix: prefix, actions: actions}) do
    template = module.__live_lift_template_source__()

    if function_exported?(module, :__live_lift_action_sources__, 0) do
      sources = module.__live_lift_action_sources__()

      {segments, next_column} =
        module.__live_lift_client_actions__()
        |> Enum.zip(actions)
        |> Enum.map_reduce(utf16_size(prefix), fn {{name, _args, body}, javascript}, column ->
          segments =
            case Map.fetch(sources, Atom.to_string(name)) do
              {:ok, {file, line}} ->
                # Generated action signatures contain only ASCII and end at the first arrow.
                {arrow, length} = :binary.match(javascript, " => ")

                [
                  {column, {file, line}},
                  {column + arrow + length, {file, action_line(body, line)}}
                ]

              :error ->
                []
            end

          {segments, column + utf16_size(javascript) + 2}
        end)

      case List.flatten(segments) do
        [] -> [{2, template}]
        segments -> [{2, template} | segments] ++ [{next_column + 1, template}]
      end
    else
      [{2, template}]
    end
  end

  defp action_line({_name, metadata, _args}, fallback) when is_list(metadata) do
    case Keyword.get(metadata, :line) do
      line when is_integer(line) and line > 0 -> line
      _ -> fallback
    end
  end

  defp action_line(_body, fallback), do: fallback

  defp utf16_size(javascript),
    do: div(byte_size(:unicode.characters_to_binary(javascript, :utf8, {:utf16, :little})), 2)

  defp vlq(value) do
    encoded = if value < 0, do: -value * 2 + 1, else: value * 2
    vlq_digits(encoded, "")
  end

  defp vlq_digits(value, output) do
    digit = Bitwise.band(value, 31)
    rest = Bitwise.bsr(value, 5)
    digit = if rest > 0, do: Bitwise.bor(digit, 32), else: digit

    output =
      output <>
        String.at("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", digit)

    if rest > 0, do: vlq_digits(rest, output), else: output
  end

  @spec compile_action(atom(), atom(), Macro.t()) :: String.t()
  def compile_action(name, arg, body) when is_atom(name) and is_atom(arg) do
    name_string = identifier!(name)
    arg_string = js_var!(arg)
    expression = compile_expr(IR.normalize(body), arg)

    "#{name_string}: (#{arg_string}) => #{expression}"
  end

  def compile_action(name, [state, event], body)
      when is_atom(name) and is_atom(state) and is_atom(event) do
    name_string = identifier!(name)
    state_string = js_var!(state)
    event_string = js_var!(event)
    expression = compile_expr(IR.normalize(body), [state, event])
    "#{name_string}: (#{state_string}, #{event_string}) => #{expression}"
  end

  defp compile_expr(value, _arg) when is_integer(value) and abs(value) <= @max_safe_integer,
    do: Integer.to_string(value)

  defp compile_expr(value, _arg) when is_float(value),
    do: "__liveLiftFloat(#{Float.to_string(value)})"

  defp compile_expr(value, _arg) when is_binary(value) or is_boolean(value) or is_nil(value),
    do: Jason.encode!(value)

  defp compile_expr({name, _, context}, arg)
       when name == arg and (is_atom(context) or is_nil(context)),
       do: js_var!(arg)

  defp compile_expr({name, _, context}, args)
       when is_list(args) and is_atom(name) and (is_atom(context) or is_nil(context)) do
    if name in args,
      do: js_var!(name),
      else: raise(ArgumentError, "unsupported client variable: #{name}")
  end

  defp compile_expr({{:., _, [source, :valid?]}, _, []}, arg) do
    compile_changeset_projection(source, :valid, arg)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Ecto, :Changeset]}, :get_field]}, _, [source, field]},
         arg
       ) do
    compile_changeset_projection(source, [:field, field], arg)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Phoenix, :HTML, :Form]}, :input_value]}, _, [form, field]},
         arg
       ) do
    compile_changeset_projection(form, [:form, :input, field], arg)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Phoenix, :Component]}, :used_input?]}, _,
          [{{:., _, [Access, :get]}, _, [form, field]}]},
         arg
       ) do
    compile_changeset_projection(form, [:form, :used, field], arg)
  end

  defp compile_expr(
         {{:., _, [{{:., _, [Access, :get]}, _, [form, field]}, :value]}, _, []},
         arg
       ) do
    compile_changeset_projection(form, [:form, :input, field], arg)
  end

  defp compile_expr({:__live_lift_changeset_projection__, _, [source, projection]}, arg),
    do: compile_changeset_projection(source, projection, arg)

  defp compile_expr({:__live_lift_error_count__, _, [meta]}, _arg) when is_atom(meta),
    do: "__liveLiftMapGet(#{js_var!(meta)}, \"count\", null)"

  defp compile_expr({:__live_lift_unsupported_error_meta__, _, []}, _arg) do
    raise ArgumentError,
          "unsupported client changeset error metadata (E052): use Keyword.get(opts, :count). See docs/errors/E052.md"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, _}, _]}, _, []} = call, _arg) do
    raise ArgumentError, "unsupported client expression: #{Macro.to_string(call)}"
  end

  defp compile_expr({{:., _, [source, key]}, _, []}, arg) when is_atom(key) do
    "__liveLiftGet(#{compile_expr(source, arg)}, #{Jason.encode!(identifier!(key))})"
  end

  defp compile_expr({:__live_lift_param_read__, _, [source, key, :map]}, arg) do
    "__liveLiftMapGet(#{compile_expr(source, arg)}, #{Jason.encode!(key)}, null)"
  end

  defp compile_expr({:__live_lift_param_read__, _, [source, key, :access]}, arg) do
    "__liveLiftMapGet(#{compile_expr(source, arg)} ?? {}, #{Jason.encode!(key)}, null)"
  end

  defp compile_expr({:__live_lift_bind_params__, _, [reads, body]}, arg) do
    parameters =
      reads |> Enum.with_index() |> Enum.map_join(", ", fn {_, i} -> "$liveLiftParam#{i}" end)

    values = Enum.map_join(reads, ", ", &compile_expr(&1, arg))
    "((#{parameters}) => #{compile_expr(body, arg)})(#{values})"
  end

  defp compile_expr({:__live_lift_bound_param__, _, [index]}, _arg), do: "$liveLiftParam#{index}"

  defp compile_expr({:%{}, _, [{:|, _, [map, fields]}]}, arg) when is_list(fields) do
    entries =
      Enum.map(fields, fn
        {key, value} when is_atom(key) ->
          "#{identifier!(key)}: #{compile_expr(value, arg)}"

        other ->
          raise ArgumentError, "unsupported client map update: #{Macro.to_string(other)}"
      end)

    "__liveLiftMapUpdate(#{compile_expr(map, arg)}, {#{Enum.join(entries, ", ")}})"
  end

  defp compile_expr({:__live_lift_assign_new__, _, [map, field, fallback]}, arg)
       when is_atom(field) do
    "__liveLiftAssignNew(#{compile_expr(map, arg)}, #{Jason.encode!(identifier!(field))}, () => #{compile_expr(fallback, arg)})"
  end

  defp compile_expr({:__live_lift_assign_many__, _, [map, fields]}, arg) do
    "__liveLiftMapMerge(#{compile_expr(map, arg)}, #{compile_expr(fields, arg)})"
  end

  defp compile_expr({:%{}, _, fields}, arg) when is_list(fields) do
    entries =
      Enum.map(fields, fn
        {key, value} when is_atom(key) ->
          "#{identifier!(key)}: #{compile_expr(value, arg)}"

        other ->
          raise ArgumentError, "unsupported client map field: #{Macro.to_string(other)}"
      end)

    "({#{Enum.join(entries, ", ")}})"
  end

  defp compile_expr({op, _, [left, right]}, arg) when op in [:+, :-, :*] do
    "__liveLiftArithmetic(#{compile_expr(left, arg)}, #{compile_expr(right, arg)}, #{Jason.encode!(Atom.to_string(op))})"
  end

  defp compile_expr({:rem, _, [left, right]}, arg),
    do: "__liveLiftRem(#{compile_expr(left, arg)}, #{compile_expr(right, arg)})"

  defp compile_expr({:<>, _, [left, right]}, arg),
    do:
      "(__liveLiftString(#{compile_expr(left, arg)}) + __liveLiftString(#{compile_expr(right, arg)}))"

  defp compile_expr({op, _, [left, right]}, arg) when op in [:<, :<=, :>, :>=] do
    "(__liveLiftNumber(#{compile_expr(left, arg)}) #{op} __liveLiftNumber(#{compile_expr(right, arg)}))"
  end

  defp compile_expr({op, _, [left, right]}, arg) when op in [:&&, :||] do
    helper = if op == :&&, do: "__liveLiftAnd", else: "__liveLiftOr"
    "#{helper}(#{compile_expr(left, arg)}, () => #{compile_expr(right, arg)})"
  end

  defp compile_expr({:+, _, [value]}, arg) do
    expression = compile_expr(value, arg)
    zero = LiveLift.FloatWire.decode(%{"$live_lift_float" => "-0.0"})

    # Some BEAM JITs implement dynamic unary plus as addition with zero.
    if Float.to_string(+zero) == "0.0" and not folded_number?(value) do
      ~s|__liveLiftArithmetic(0, #{expression}, "+")|
    else
      ~s|__liveLiftUnary(#{expression}, "+")|
    end
  end

  defp compile_expr({:-, _, [value]}, arg),
    do: ~s|__liveLiftUnary(#{compile_expr(value, arg)}, "-")|

  defp compile_expr({:!, _, [value]}, arg), do: "(!__liveLiftTruthy(#{compile_expr(value, arg)}))"

  defp compile_expr({:++, _, [left, right]}, arg) do
    "__liveLiftList(#{compile_expr(left, arg)}).concat(__liveLiftList(#{compile_expr(right, arg)}))"
  end

  defp compile_expr({:length, _, [value]}, arg),
    do: compile_list_count(value, arg)

  defp compile_expr({{:., _, [{:__aliases__, _, [:List]}, :delete]}, _, [list, value]}, args) do
    "__liveLiftListDelete(#{compile_expr(list, args)}, #{compile_expr(value, args)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:List]}, :delete_at]}, _, [list, index]}, args) do
    "__liveLiftListEdit(#{compile_expr(list, args)}, #{compile_expr(index, args)}, \"delete_at\")"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:List]}, operation]}, _, [list, index, value]},
         args
       )
       when operation in [:insert_at, :replace_at] do
    "__liveLiftListEdit(#{compile_expr(list, args)}, #{compile_expr(index, args)}, #{Jason.encode!(operation)}, #{compile_expr(value, args)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :reverse]}, _, [list]}, arg),
    do: "[...__liveLiftList(#{compile_expr(list, arg)})].reverse()"

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, operation]}, _, [_map]}, _args)
       when operation in [:keys, :values] do
    raise ArgumentError,
          "unsupported client expression: Map.#{operation}/1 has no portable iteration order; " <>
            "use Enum.count/1 or an explicitly ordered list"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :sort]}, _, [list]}, args) do
    case list do
      {{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _,
       [
         {{:., _, [{:__aliases__, _, [:Map]}, :keys]}, _, [map]},
         {:&, _, [{:/, _, [{{:., _, [{:__aliases__, _, [:Atom]}, :to_string]}, _, []}, 1]}]}
       ]} ->
        "Object.keys(__liveLiftMap(#{compile_expr(map, args)})).sort()"

      _ ->
        raise ArgumentError,
              "unsupported client expression: Enum.sort/1; use Enum.sort_by/2 for lists"
    end
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :put]}, _, [map, key, value]}, arg)
       when is_atom(key) do
    "__liveLiftMapPut(#{compile_expr(map, arg)}, #{Jason.encode!(identifier!(key))}, #{compile_expr(value, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [map, key]}, arg)
       when is_atom(key) do
    "__liveLiftMapGet(#{compile_expr(map, arg)}, #{Jason.encode!(identifier!(key))}, null)"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [map, key, fallback]}, arg)
       when is_atom(key) do
    "__liveLiftMapGet(#{compile_expr(map, arg)}, #{Jason.encode!(identifier!(key))}, #{compile_expr(fallback, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :merge]}, _, [left, right]}, arg) do
    "__liveLiftMapMerge(#{compile_expr(left, arg)}, #{compile_expr(right, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :delete]}, _, [map, key]}, arg)
       when is_atom(key) do
    "__liveLiftMapDelete(#{compile_expr(map, arg)}, #{Jason.encode!(identifier!(key))})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :take]}, _, [map, keys]}, arg)
       when is_list(keys) do
    if Enum.all?(keys, &is_atom/1) do
      names = Enum.map(keys, &identifier!/1)
      "__liveLiftMapTake(#{compile_expr(map, arg)}, #{Jason.encode!(names)})"
    else
      raise ArgumentError,
            "unsupported client Map.take/2 keys: use a literal list of atom keys or move this handler to the server"
    end
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Map]}, :take]}, _, [_map, _keys]}, _arg) do
    raise ArgumentError,
          "unsupported client Map.take/2 keys: use a literal list of atom keys or move this handler to the server"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _,
          [
            {{:., _, [{{:., _, [Access, :get]}, _, [form, field]}, :errors]}, _, []},
            {:fn, _, [{:->, _, [[{{message, _, context}, {meta, _, meta_context}}], body]}]}
          ]},
         args
       )
       when is_atom(message) and is_atom(meta) and message != meta and is_atom(context) and
              is_atom(meta_context) do
    errors = compile_changeset_projection(form, [:form, :errors, field], args)

    body =
      Macro.prewalk(body, fn
        {{:., _, [{:__aliases__, _, [:Keyword]}, :get]}, _, [{^meta, _, ^meta_context}, :count]} ->
          {:__live_lift_error_count__, [], [meta]}

        {^meta, _, ^meta_context} ->
          {:__live_lift_unsupported_error_meta__, [], []}

        node ->
          node
      end)

    callback = compile_expr(body, List.wrap(args) ++ [message, meta])
    "#{errors}.map(([#{js_var!(message)}, #{js_var!(meta)}]) => #{callback})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, operation]}, _,
          [list, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when operation in [:map, :filter, :reject, :any?, :all?] and is_atom(variable) and
              (is_atom(context) or is_nil(context)) do
    variable_name = js_var!(variable)
    callback = compile_expr(body, List.wrap(args) ++ [variable])

    method =
      case operation do
        :map -> "map"
        :any? -> "some"
        :all? -> "every"
        _ -> "filter"
      end

    result =
      case operation do
        :map -> callback
        :reject -> "!__liveLiftTruthy(#{callback})"
        _ -> "__liveLiftTruthy(#{callback})"
      end

    "__liveLiftList(#{compile_expr(list, args)}).#{method}((#{variable_name}) => #{result})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :member?]}, _, [list, value]}, arg) do
    "__liveLiftMember(#{compile_expr(list, arg)}, #{compile_expr(value, arg)})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :find]}, _,
          [list, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    compile_find(list, nil, variable, body, args)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :find]}, _,
          [list, fallback, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    compile_find(list, fallback, variable, body, args)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :reduce]}, _,
          [list, {:fn, _, [{:->, _, [[{item, _, item_context}, {acc, _, acc_context}], body]}]}]},
         args
       )
       when is_atom(item) and is_atom(acc) and item != acc and
              (is_atom(item_context) or is_nil(item_context)) and
              (is_atom(acc_context) or is_nil(acc_context)) do
    compile_reduce(list, nil, body, item, acc, args, false)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :reduce]}, _,
          [
            list,
            initial,
            {:fn, _, [{:->, _, [[{item, _, item_context}, {acc, _, acc_context}], body]}]}
          ]},
         args
       )
       when is_atom(item) and is_atom(acc) and item != acc and
              (is_atom(item_context) or is_nil(item_context)) and
              (is_atom(acc_context) or is_nil(acc_context)) do
    compile_reduce(list, initial, body, item, acc, args, true)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :sort_by]}, _,
          [list, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    name = js_var!(variable)
    key = compile_expr(body, List.wrap(args) ++ [variable])
    "__liveLiftSortBy(#{compile_expr(list, args)}, (#{name}) => #{key})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :count]}, _, [list]}, args) do
    compile_list_count(list, args)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :count]}, _,
          [list, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    name = js_var!(variable)
    predicate = compile_expr(body, List.wrap(args) ++ [variable])
    "__liveLiftCount(#{compile_expr(list, args)}, (#{name}) => #{predicate})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, [list]}, args) do
    "__liveLiftJoin(#{compile_expr(list, args)}, \"\")"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, [list, separator]}, args) do
    "__liveLiftJoin(#{compile_expr(list, args)}, #{compile_expr(separator, args)})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :flat_map]}, _,
          [list, {:fn, _, [{:->, _, [[{variable, _, context}], body]}]}]},
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    name = js_var!(variable)
    projection = compile_expr(body, List.wrap(args) ++ [variable])
    "__liveLiftFlatMap(#{compile_expr(list, args)}, (#{name}) => #{projection})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:Enum]}, :with_index]}, _,
          [
            list,
            {:fn, _, [{:->, _, [[{item, _, item_context}, {index, _, index_context}], body]}]}
          ]},
         args
       )
       when is_atom(item) and is_atom(index) and item != index and
              (is_atom(item_context) or is_nil(item_context)) and
              (is_atom(index_context) or is_nil(index_context)) do
    item_name = js_var!(item)
    index_name = js_var!(index)
    result = compile_expr(body, List.wrap(args) ++ [item, index])
    "__liveLiftWithIndex(#{compile_expr(list, args)}, (#{item_name}, #{index_name}) => #{result})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :with_index]}, _, args}, _context)
       when is_list(args) and length(args) in [1, 2] do
    raise ArgumentError,
          "unsupported client Enum.with_index tuple output; use Enum.with_index(list, fn item, index -> %{item: item, index: index} end) or move this handler to the server"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, operation]}, _, [list, count]}, arg)
       when operation in [:take, :drop] do
    helper = if operation == :take, do: "__liveLiftTake", else: "__liveLiftDrop"
    "#{helper}(#{compile_expr(list, arg)}, #{compile_expr(count, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Enum]}, :uniq]}, _, [list]}, arg) do
    "__liveLiftUniq(#{compile_expr(list, arg)})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :contains?]}, _, [text, patterns]},
         arg
       ) do
    "__liveLiftContains(#{compile_expr(text, arg)}, #{compile_expr(patterns, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:String]}, :trim]}, _, [text]}, arg) do
    "__liveLiftTrim(#{compile_expr(text, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:String]}, :downcase]}, _, [text]}, arg) do
    "__liveLiftDowncase(#{compile_expr(text, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:String]}, :split]}, _, [text]}, arg) do
    "__liveLiftSplitWhitespace(#{compile_expr(text, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:String]}, :split]}, _, [text, pattern]}, arg) do
    "__liveLiftSplit(#{compile_expr(text, arg)}, #{compile_expr(pattern, arg)}, false, null)"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :split]}, _, [text, pattern, options]},
         arg
       )
       when is_list(options) do
    {trim, parts} = split_options!(options)

    "__liveLiftSplit(#{compile_expr(text, arg)}, #{compile_expr(pattern, arg)}, #{trim}, #{parts})"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :split]}, _, [_text, _pattern, _options]},
         _arg
       ) do
    raise ArgumentError,
          "unsupported client String.split/3 options; use literal trim: true/false and positive parts: n, or move this handler to the server"
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :replace]}, _, [text, pattern, replacement]},
         arg
       ) do
    compile_replace(text, pattern, replacement, "true", arg)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :replace]}, _,
          [text, pattern, replacement, options]},
         arg
       )
       when is_list(options) do
    global = replace_options!(options)
    compile_replace(text, pattern, replacement, global, arg)
  end

  defp compile_expr(
         {{:., _, [{:__aliases__, _, [:String]}, :replace]}, _,
          [_text, _pattern, _replacement, _options]},
         _arg
       ) do
    raise ArgumentError,
          "unsupported client String.replace/4 options; use literal global: true/false or move this handler to the server"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:String]}, :length]}, _, [text]}, arg) do
    "__liveLiftStringLength(#{compile_expr(text, arg)})"
  end

  defp compile_expr({{:., _, [{:__aliases__, _, [:Integer]}, :to_string]}, _, [value]}, arg) do
    "String(__liveLiftInt(#{compile_expr(value, arg)}))"
  end

  defp compile_expr({:__live_lift_if__, _, [condition, yes, no]}, args) do
    "(#{compile_test(condition, args)} ? #{compile_expr(yes, args)} : #{compile_expr(no, args)})"
  end

  defp compile_expr({:cond, _, [[do: clauses]]}, arg) when is_list(clauses) and clauses != [] do
    Enum.reduce(Enum.reverse(clauses), "__liveLiftCondFailure()", fn
      {:->, _, [[condition], result]}, fallback ->
        "(#{compile_test(condition, arg)} ? #{compile_expr(result, arg)} : #{fallback})"

      other, _fallback ->
        raise ArgumentError,
              "unsupported client cond clause: #{Macro.to_string(other)}; use one condition per clause"
    end)
  end

  defp compile_expr({:cond, _, _}, _arg) do
    raise ArgumentError,
          "unsupported client cond: use a nonempty do block with one condition per clause"
  end

  defp compile_expr({:case, _, [value, [do: clauses]]}, args)
       when is_list(clauses) and clauses != [] do
    branches =
      Enum.map(clauses, fn
        {:->, _, [[{:when, _, _}], _result]} ->
          raise ArgumentError,
                "unsupported client case guard; use an unguarded pattern or move this handler to the server"

        {:->, _, [[pattern], result]} ->
          {descriptor, names} = compile_case_pattern(pattern)
          inputs = Enum.map_join(names, ", ", &"$liveLiftCaseBindings[#{Jason.encode!(&1)}]")
          parameters = Enum.map_join(names, ", ", &js_var!/1)

          "if (__liveLiftMatch($liveLiftCaseValue, #{Jason.encode!(descriptor)}, " <>
            "($liveLiftCaseBindings = Object.create(null)))) { " <>
            "return ((#{parameters}) => #{compile_expr(result, List.wrap(args) ++ Enum.map(names, &String.to_atom/1))})(#{inputs}); }"

        other ->
          raise ArgumentError,
                "unsupported client case clause: #{Macro.to_string(other)}; use one unguarded pattern per clause"
      end)

    "(($liveLiftCaseValue) => { let $liveLiftCaseBindings; " <>
      "#{Enum.join(branches, " ")} return __liveLiftCaseFailure(); })(#{compile_expr(value, args)})"
  end

  defp compile_expr({:case, _, _}, _args) do
    raise ArgumentError,
          "unsupported client case: use a nonempty do block with unguarded patterns"
  end

  defp compile_expr({:__live_lift_helper_failure__, _, [name]}, _args) when is_binary(name),
    do: "__liveLiftHelperFailure(#{Jason.encode!(name)})"

  defp compile_expr({op, _, [left, right]}, arg) when op in [:==, :!=] do
    comparison = "__liveLiftEqual(#{compile_expr(left, arg)}, #{compile_expr(right, arg)})"
    if op == :==, do: comparison, else: "(!#{comparison})"
  end

  defp compile_expr(values, arg) when is_list(values) do
    "[#{Enum.map_join(values, ", ", &compile_expr(&1, arg))}]"
  end

  defp compile_expr(other, _arg) do
    raise ArgumentError, "unsupported client expression: #{Macro.to_string(other)}"
  end

  defp compile_changeset_projection({:case, meta, [input, [do: clauses]]}, projection, arg) do
    projected =
      Enum.map(clauses, fn
        {:->, _, [_, {:__live_lift_helper_failure__, _, _}]} = failure ->
          failure

        {:->, meta, [pattern, expression]} ->
          {:->, meta,
           [pattern, {:__live_lift_changeset_projection__, meta, [expression, projection]}]}
      end)

    compile_expr({:case, meta, [input, [do: projected]]}, arg)
  end

  defp compile_changeset_projection(form, [:form | projection], arg) do
    {source, projection} = Changeset.form!(form, projection)
    compile_changeset_projection(source, projection, arg)
  end

  defp compile_changeset_projection(source, projection, arg),
    do: Changeset.expression!(source, projection, &compile_expr(&1, arg))

  defp compile_list_count(list, args) do
    case list do
      {{:., _, [{:__aliases__, _, [:Map]}, operation]}, _, [map]}
      when operation in [:keys, :values] ->
        "Object.keys(__liveLiftMap(#{compile_expr(map, args)})).length"

      _ ->
        "__liveLiftList(#{compile_expr(list, args)}).length"
    end
  end

  defp compile_test(condition, args) do
    expression = compile_expr(condition, args)

    case IR.test_type(condition) do
      :boolean -> expression
      :value -> "__liveLiftTruthy(#{expression})"
    end
  end

  defp split_options!(options) do
    unless Keyword.keyword?(options) do
      raise ArgumentError,
            "unsupported client String.split/3 options; use literal trim: true/false and positive parts: n, or move this handler to the server"
    end

    keys = Keyword.keys(options)
    trim = Keyword.get(options, :trim, false)
    parts = Keyword.get(options, :parts, :infinity)

    unless Enum.uniq(keys) == keys and Enum.all?(keys, &(&1 in [:trim, :parts])) and
             is_boolean(trim) and
             (parts == :infinity or
                (is_integer(parts) and parts > 0 and parts <= @max_safe_integer)) do
      raise ArgumentError,
            "unsupported client String.split/3 options; use literal trim: true/false and positive parts: n, or move this handler to the server"
    end

    {Jason.encode!(trim), if(parts == :infinity, do: "null", else: Integer.to_string(parts))}
  end

  defp replace_options!(options) do
    unless Keyword.keyword?(options) and Enum.all?(Keyword.keys(options), &(&1 == :global)) and
             length(options) <= 1 and is_boolean(Keyword.get(options, :global, true)) do
      raise ArgumentError,
            "unsupported client String.replace/4 options; use literal global: true/false or move this handler to the server"
    end

    Jason.encode!(Keyword.get(options, :global, true))
  end

  defp compile_replace(
         text,
         pattern,
         {:fn, _, [{:->, _, [[{variable, _, context}], body]}]},
         global,
         args
       )
       when is_atom(variable) and (is_atom(context) or is_nil(context)) do
    name = js_var!(variable)
    expression = compile_expr(body, List.wrap(args) ++ [variable])

    "__liveLiftReplace(#{compile_expr(text, args)}, #{compile_expr(pattern, args)}, (#{name}) => #{expression}, #{global})"
  end

  defp compile_replace(text, pattern, replacement, global, args) do
    "__liveLiftReplace(#{compile_expr(text, args)}, #{compile_expr(pattern, args)}, #{compile_expr(replacement, args)}, #{global})"
  end

  defp compile_find(list, fallback, variable, body, args) do
    name = js_var!(variable)
    predicate = compile_expr(body, List.wrap(args) ++ [variable])

    "__liveLiftFind(#{compile_expr(list, args)}, #{compile_expr(fallback, args)}, (#{name}) => #{predicate})"
  end

  defp compile_reduce(list, initial, body, item, acc, args, seeded) do
    item_name = js_var!(item)
    acc_name = js_var!(acc)
    expression = compile_expr(body, List.wrap(args) ++ [item, acc])

    "__liveLiftReduce(#{compile_expr(list, args)}, #{compile_expr(initial, args)}, " <>
      "(#{item_name}, #{acc_name}) => #{expression}, #{seeded})"
  end

  # BEAM can fold plus applied to a constant expression. Elixir handles a
  # signed number token through its own unary operator path.
  defp folded_number?({op, _, [left, right]}) when op in [:+, :-, :*],
    do: constant_number?(left) and constant_number?(right)

  defp folded_number?({op, _, [value]}) when op in [:+, :-], do: folded_number?(value)

  defp folded_number?({:__live_lift_if__, _, [condition, yes, no]})
       when is_boolean(condition) or is_nil(condition) or is_number(condition) or
              is_binary(condition),
       do: constant_number?(if(condition, do: yes, else: no))

  defp folded_number?({:case, _, [value, [do: clauses]]})
       when is_number(value) or is_binary(value) or is_boolean(value) or is_nil(value),
       do: Enum.all?(clauses, fn {:->, _, [_, result]} -> constant_number?(result) end)

  defp folded_number?(_), do: false

  defp constant_number?(value) when is_number(value), do: true
  defp constant_number?({op, _, [value]}) when op in [:+, :-], do: constant_number?(value)
  defp constant_number?(expression), do: folded_number?(expression)

  defp compile_case_pattern(pattern) do
    {descriptor, names} = case_pattern(pattern)

    if length(names) != length(Enum.uniq(names)) do
      raise ArgumentError,
            "unsupported client case pattern: bind each variable once; use ^ for matching an existing value on the server"
    end

    {descriptor, names}
  end

  defp case_pattern(value)
       when (is_integer(value) and abs(value) <= @max_safe_integer) or is_float(value) or
              is_binary(value) or is_boolean(value) or is_nil(value),
       do: {%{type: "literal", value: LiveLift.FloatWire.encode(value)}, []}

  defp case_pattern({operation, _, [value]})
       when operation in [:+, :-] and is_number(value) do
    signed = if operation == :-, do: -value, else: +value
    case_pattern(signed)
  end

  defp case_pattern({:_, _, context}) when is_atom(context) or is_nil(context),
    do: {%{type: "wildcard"}, []}

  defp case_pattern({:=, _, [left, right]}) do
    {left_pattern, left_names} = case_pattern(left)
    {right_pattern, right_names} = case_pattern(right)
    {%{type: "alias", left: left_pattern, right: right_pattern}, left_names ++ right_names}
  end

  defp case_pattern({name, _, context})
       when is_atom(name) and (is_atom(context) or is_nil(context)) do
    identifier!(name)
    {%{type: "variable", name: Atom.to_string(name)}, [Atom.to_string(name)]}
  end

  defp case_pattern({:%{}, _, fields}) when is_list(fields) do
    {entries, names} =
      Enum.map_reduce(fields, [], fn
        {key, value}, acc when is_atom(key) ->
          key = Atom.to_string(key)
          safe_case_key!(key)
          {descriptor, bound} = case_pattern(value)
          {[key, descriptor], acc ++ bound}

        other, _acc ->
          raise ArgumentError,
                "unsupported client case map pattern: #{Macro.to_string(other)}; use safe atom keys"
      end)

    if length(entries) != length(Enum.uniq_by(entries, &hd/1)) do
      raise ArgumentError, "unsupported client case map pattern: duplicate key"
    end

    {%{type: "map", entries: entries}, names}
  end

  defp case_pattern(values) when is_list(values) do
    case List.last(values) do
      {:|, _, [head, tail]} ->
        prefix = Enum.drop(values, -1) ++ [head]
        {tail_pattern, tail_names} = case_pattern(tail)

        Enum.reduce(Enum.reverse(prefix), {tail_pattern, tail_names}, fn item, {rest, names} ->
          {head_pattern, head_names} = case_pattern(item)
          {%{type: "cons", head: head_pattern, tail: rest}, head_names ++ names}
        end)

      _ ->
        {items, names} =
          Enum.map_reduce(values, [], fn item, acc ->
            {descriptor, bound} = case_pattern(item)
            {descriptor, acc ++ bound}
          end)

        {%{type: "list", items: items}, names}
    end
  end

  defp case_pattern(other) do
    raise ArgumentError,
          "unsupported client case pattern: #{Macro.to_string(other)}; use literals, lists, maps, variables or _"
  end

  defp safe_case_key!(key) do
    unless Regex.match?(~r/^[a-zA-Z_][a-zA-Z0-9_]*\z/, key) and
             key not in @reserved do
      raise ArgumentError, "unsupported client case map key: #{inspect(key)}"
    end
  end

  defp identifier!(name) do
    identifier = Atom.to_string(name)

    if Regex.match?(@identifier, identifier) and identifier not in @reserved do
      identifier
    else
      raise ArgumentError, "unsupported client identifier: #{identifier}"
    end
  end

  defp js_var!(name) when is_atom(name), do: name |> identifier!() |> js_var!()

  defp js_var!(name) when is_binary(name) do
    if name in @js_reserved_words, do: "$liveLiftVar_" <> name, else: name
  end

  defp compile_parts(module) do
    unless function_exported?(module, :__live_lift_client_actions__, 0) do
      raise ArgumentError, "#{inspect(module)} has no LiveLift client actions"
    end

    actions = module.__live_lift_client_actions__()
    entries = Enum.map(actions, fn {name, arg, body} -> compile_action(name, arg, body) end)
    template = module.__live_lift_client_template__()

    if is_list(template) do
      known_actions = MapSet.new(actions, fn {name, _, _} -> Atom.to_string(name) end)

      for action_name <- template_actions(template),
          not function_exported?(module, :__live_lift_component__, 0),
          not MapSet.member?(known_actions, action_name) do
        raise ArgumentError, "unknown client template action: #{action_name}"
      end
    end

    {entries, template}
  end

  defp template_actions(nodes, visited \\ MapSet.new()) do
    Enum.flat_map(nodes, fn
      %{type: "element", attrs: attrs, children: children} ->
        actions =
          for %{name: name, value: value} <- attrs,
              name in ~w(data-live-lift-action data-live-lift-input data-live-lift-change data-live-lift-submit),
              do: value

        actions ++ template_actions(children, visited)

      %{type: "component", module: name} ->
        module = component_module!(name)

        if MapSet.member?(visited, module) do
          raise ArgumentError, "recursive LiveLift client component: #{name}"
        end

        template_actions(module.__live_lift_client_template__(), MapSet.put(visited, module))

      _ ->
        []
    end)
  end

  defp expand_components(modules) do
    Enum.reduce(modules, MapSet.new(), &collect_components(&1, &2)) |> MapSet.to_list()
  end

  defp collect_components(module, seen) do
    if MapSet.member?(seen, module) do
      seen
    else
      seen = MapSet.put(seen, module)
      template = module.__live_lift_client_template__()

      unless is_list(template),
        do: raise(ArgumentError, "#{inspect(module)} has no client_template")

      template
      |> component_names()
      |> Enum.reduce(seen, fn name, acc -> collect_components(component_module!(name), acc) end)
    end
  end

  defp component_names(nodes) do
    Enum.flat_map(nodes, fn
      %{type: "component", module: name} -> [name]
      %{type: "element", children: children} -> component_names(children)
      _ -> []
    end)
  end

  defp component_module!(name) do
    module = Module.concat(String.split(name, "."))

    unless Code.ensure_loaded?(module) and
             function_exported?(module, :__live_lift_component__, 0) and
             function_exported?(module, :__live_lift_client_template__, 0) do
      raise ArgumentError, "unknown LiveLift client component: #{name}"
    end

    module
  end
end
