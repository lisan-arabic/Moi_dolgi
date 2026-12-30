// Решает JS-задачи YouTube в изолированной области: код плеера не видит ни страницу, ни мост с телефоном.
(function () {
  const ALLOW = ['Object','Array','Math','Date','String','Number','Boolean','RegExp','Error','TypeError','RangeError','SyntaxError',
    'ReferenceError','URIError','EvalError','JSON','Map','Set','WeakMap','WeakSet','WeakRef','Symbol','Promise','Proxy','Reflect','BigInt',
    'parseInt','parseFloat','isNaN','isFinite','encodeURIComponent','decodeURIComponent','encodeURI','decodeURI','escape','unescape',
    'NaN','Infinity','ArrayBuffer','DataView','Uint8Array','Int8Array','Uint8ClampedArray','Uint16Array','Int16Array','Uint32Array',
    'Int32Array','Float32Array','Float64Array','BigInt64Array','BigUint64Array','URL','URLSearchParams','TextEncoder','TextDecoder','Intl'];
  function sandbox() {
    const g = Object.create(null);
    for (const k of ALLOW) if (k in window) g[k] = window[k];
    g.globalThis = g;
    return new Proxy(g, {
      has: () => true,
      get: (t, k) => k === Symbol.unscopables ? undefined : t[k],
      set: (t, k, v) => { t[k] = v; return true; },
    });
  }
  function SafeFunction(...a) {
    const body = a.pop();
    return Function('__sb', 'with(__sb){return function(' + a.join(',') + '){' + body + '\n}}')(sandbox());
  }
  window.runSolver = function (code) {
    let out = '';
    const con = { log: (x) => { out += x + '\n'; } };
    Function('console', 'Function', code)(con, SafeFunction);
    return out;
  };
})();
