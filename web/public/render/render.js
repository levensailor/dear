/*
 * Dear's math and diagram renderer. The same file runs on macOS and iOS (in the note's web view) and on the web.
 * Markdown leaves placeholders: .dear-math[data-tex] (add .dear-math-display for a block) and
 * .dear-diagram[data-diagram]. Load katex.min.js and mermaid.min.js first when a note has them.
 * Nothing here touches the network: KaTeX and Mermaid draw from the source text alone.
 */
(function (scope) {
  'use strict';
  var count = 0;
  var configured = false;

  function firstLine(error) {
    var text = String((error && error.message) || error || 'Could not render');
    return text.split('\n')[0].trim() || 'Could not render';
  }

  /** KaTeX HTML for one formula, or the reason it failed. */
  function math(tex, display) {
    if (!scope.katex) return { error: 'Math renderer is not loaded' };
    try {
      return { html: scope.katex.renderToString(tex, { displayMode: !!display, throwOnError: true, strict: 'ignore', trust: false, output: 'htmlAndMathml' }) };
    } catch (error) {
      return { error: firstLine(error) };
    }
  }

  /** Mermaid SVG for one diagram, or the reason it failed. Theme colors come from CSS variables, not from here. */
  function diagram(source) {
    var mermaid = scope.mermaid;
    if (!mermaid) return Promise.resolve({ error: 'Diagram renderer is not loaded' });
    if (!configured) {
      mermaid.initialize({ startOnLoad: false, securityLevel: 'strict' });
      configured = true;
    }
    count += 1;
    return Promise.resolve()
      .then(function () { return mermaid.render('dear-diagram-' + count, source); })
      .then(function (result) { return { svg: result.svg }; }, function (error) { return { error: firstLine(error) }; });
  }

  /** Drops anything in a drawing that could run code or fetch something. */
  function clean(svg) {
    if (typeof DOMParser === 'undefined') return null;
    var parsed = new DOMParser().parseFromString(svg, 'image/svg+xml');
    var root = parsed.documentElement;
    if (!root || root.localName !== 'svg' || parsed.getElementsByTagName('parsererror').length) return null;
    var nodes = [root].concat(Array.prototype.slice.call(root.getElementsByTagName('*')));
    nodes.forEach(function (node) {
      var name = node.localName.toLowerCase();
      if (name === 'script' || name === 'foreignobject' || name === 'iframe' || name === 'image') { node.remove(); return; }
      Array.prototype.slice.call(node.attributes).forEach(function (attribute) {
        var key = attribute.name.toLowerCase();
        var value = attribute.value.trim().toLowerCase();
        if (key.indexOf('on') === 0) node.removeAttribute(attribute.name);
        else if ((key === 'href' || key === 'xlink:href') && value.charAt(0) !== '#') node.removeAttribute(attribute.name);
        else if (value.indexOf('url(') !== -1 && !/url\(\s*['"]?#/.test(value)) node.removeAttribute(attribute.name);
      });
    });
    return document.importNode(root, true);
  }

  function failed(element, kind, message, source, block) {
    element.classList.add('dear-render-failed');
    element.textContent = '';
    var shown = document.createElement(block ? 'pre' : 'code');
    shown.className = 'dear-render-source';
    shown.textContent = source;
    var note = document.createElement(block ? 'div' : 'span');
    note.className = 'dear-render-error';
    note.setAttribute('role', 'note');
    note.textContent = kind + ' error: ' + message;
    element.appendChild(shown);
    element.appendChild(note);
  }

  /** Draws every placeholder under root that has not been drawn yet. Resolves when the last diagram is in. */
  function apply(root) {
    var formulas = Array.prototype.slice.call(root.querySelectorAll('.dear-math[data-tex]:not([data-rendered])'));
    formulas.forEach(function (element) {
      var display = element.classList.contains('dear-math-display');
      var result = math(element.getAttribute('data-tex'), display);
      element.setAttribute('data-rendered', '');
      if (result.html !== undefined) element.innerHTML = result.html;
      else failed(element, 'Math', result.error, element.getAttribute('data-markdown') || element.getAttribute('data-tex'), display);
    });
    var drawings = Array.prototype.slice.call(root.querySelectorAll('.dear-diagram[data-diagram]:not([data-rendered])'));
    return drawings.reduce(function (previous, element) {
      return previous.then(function () {
        var source = element.getAttribute('data-diagram');
        element.setAttribute('data-rendered', '');
        return diagram(source).then(function (result) {
          var svg = result.svg !== undefined ? clean(result.svg) : null;
          if (svg) {
            element.textContent = '';
            element.appendChild(svg);
          } else {
            failed(element, 'Diagram', result.error || 'The drawing could not be shown', source, true);
          }
        });
      });
    }, Promise.resolve());
  }

  scope.DearRender = { math: math, diagram: diagram, apply: apply };
})(typeof globalThis !== 'undefined' ? globalThis : this);
