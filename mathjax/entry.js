// Source of Resources/lemma-mathjax.js. Rebuild with ./build-mathjax.sh
import {mathjax} from 'mathjax-full/js/mathjax.js';
import {TeX} from 'mathjax-full/js/input/tex.js';
import {SVG} from 'mathjax-full/js/output/svg.js';
import {liteAdaptor} from 'mathjax-full/js/adaptors/liteAdaptor.js';
import {RegisterHTMLHandler} from 'mathjax-full/js/handlers/html.js';
import {AllPackages} from 'mathjax-full/js/input/tex/AllPackages.js';

const adaptor = liteAdaptor();
RegisterHTMLHandler(adaptor);
const packages = AllPackages.filter(p =>
  p !== 'autoload' && p !== 'require' && p !== 'noundefined' && p !== 'noerrors');
const svgOutput = new SVG({fontCache: 'none'});
let doc = null;

function freshDoc() {
  const tex = new TeX({packages, formatError: (jax, err) => { throw err; }});
  doc = mathjax.document('', {InputJax: tex, OutputJax: svgOutput});
}

// Start a new macro scope: forget earlier \newcommand's, then run definitions.
globalThis.lemmaReset = function (definitions) {
  freshDoc();
  if (definitions && definitions.trim().length) {
    try { doc.convert(definitions, {display: false}); } catch (e) { /* reported per formula */ }
  }
};

globalThis.lemmaRender = function (src, display) {
  if (!doc) freshDoc();
  try {
    const node = doc.convert(src, {display: !!display, em: 10, ex: 4.31, containerWidth: 1e6});
    return JSON.stringify({svg: adaptor.innerHTML(node)});
  } catch (e) {
    return JSON.stringify({error: String((e && e.message) || e)});
  }
};
